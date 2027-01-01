mod common;
use common::*;
use fit_core::*;

fn names(s: &Store, search: &str, group: Option<&str>) -> Vec<String> {
    s.exercises(search, group)
        .unwrap()
        .into_iter()
        .map(|e| e.name)
        .collect()
}

#[test]
fn syncing_twice_does_not_duplicate() {
    let mut s = store();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    assert_eq!(s.exercises("", None).unwrap().len(), 6);
    s.sync_catalog(
        &CATALOG.replace("[\"Barbell\"]", "[\"Dumbbells\"]"),
        KINDS,
        COMMON,
    )
    .unwrap();
    assert_eq!(s.exercise("squat").unwrap().equipment, ["Dumbbells"]);
}

#[test]
fn the_same_catalogue_writes_nothing_and_every_change_in_a_newer_one_arrives() {
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("a.db");
    let mut s = Store::open(path.to_str().unwrap()).unwrap();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    // Another connection sees this number move when anything was written.
    let other = rusqlite::Connection::open(&path).unwrap();
    let written = || -> i64 {
        other
            .query_row("PRAGMA data_version", [], |r| r.get(0))
            .unwrap()
    };
    let before = written();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    assert_eq!(written(), before);

    // What a newer app brings to the data of an older one: each column on its own.
    let newer = [
        (CATALOG.replace("Barbell Squat", "Back Squat"), KINDS, COMMON),
        (CATALOG.replace("[\"Barbell\"]", "[\"Dumbbells\"]"), KINDS, COMMON),
        (CATALOG.replace("\"Quads\"", "\"Glutes\""), KINDS, COMMON),
        (CATALOG.replace("\"mistakes\":[]},\n {\"id\":\"plank\"", "\"mistakes\":[{\"id\":\"knees\",\"label\":\"Knees fall in\",\"region\":\"knees\"}]},\n {\"id\":\"plank\""), KINDS, COMMON),
        (CATALOG.into(), r#"{"plank":"Duration","dip":"BodyweightAdded","squat":"Duration"}"#, COMMON),
        (CATALOG.into(), KINDS, r#"["machine","squat"]"#),
        (CATALOG.into(), KINDS, r#"["row"]"#),
    ];
    let mut seen = vec![format!("{:?}", s.exercise("squat").unwrap())];
    let mut order = vec![names(&s, "", None)];
    for (catalog, kinds, common) in newer {
        let before = written();
        s.sync_catalog(&catalog, kinds, common).unwrap();
        assert_ne!(written(), before, "{catalog} {kinds} {common}");
        seen.push(format!("{:?}", s.exercise("squat").unwrap()));
        order.push(names(&s, "", None));
    }
    // The first five change the exercise itself, the last two only where it stands in the list.
    for i in 1..=5 {
        assert_ne!(seen[i], seen[i - 1], "change {i}");
    }
    assert_ne!(order[6], order[5]);
    assert_ne!(order[7], order[6]);
}

#[test]
fn search_matches_all_words_in_any_order() {
    assert_eq!(
        names(&store(), "press BENCH", None),
        ["Dumbbell Bench Press"]
    );
    assert!(names(&store(), "100% _", None).is_empty());
}

#[test]
fn group_comes_from_the_biggest_muscle() {
    assert_eq!(names(&store(), "", Some("Back")), ["Seated Cable Row"]);
    assert!(names(&store(), "", Some("Arms")).is_empty());
}

#[test]
fn unknown_kind_id_is_an_error_and_missing_kind_is_weight_and_reps() {
    let mut s = store();
    assert!(s
        .sync_catalog(CATALOG, r#"{"nope":"Duration"}"#, COMMON)
        .is_err());
    assert_eq!(s.exercise("press").unwrap().kind, Kind::WeightReps);
    assert_eq!(s.exercise("plank").unwrap().kind, Kind::Duration);
}

fn custom(s: &mut Store, name: &str) -> fit_core::Result<Exercise> {
    s.create_exercise(NewExercise {
        name: name.into(),
        kind: Kind::WeightReps,
        muscle: "Chest".into(),
        clip_id: Some("machine".into()),
    })
}

#[test]
fn custom_exercise_needs_a_name() {
    assert!(custom(&mut store(), "  ").is_err());
}

#[test]
fn unused_custom_exercise_is_deleted_and_used_one_is_hidden() {
    let mut s = store();
    let a = custom(&mut s, "Low cable").unwrap();
    assert!(a.custom);
    s.delete_exercise(&a.id).unwrap();
    assert!(s.exercise(&a.id).is_err());

    let b = custom(&mut s, "High cable").unwrap();
    s.start_workout(None, 1).unwrap();
    s.add_exercises(vec![b.id.clone()]).unwrap();
    s.delete_exercise(&b.id).unwrap();
    assert!(names(&s, "high", None).is_empty());
    assert_eq!(s.exercise(&b.id).unwrap().name, "High cable");
    assert_eq!(s.active_workout().unwrap().unwrap().exercises.len(), 1);
}

#[test]
fn catalogue_exercise_cannot_be_deleted() {
    assert!(store().delete_exercise("press").is_err());
}

#[test]
fn what_you_do_comes_first_then_what_most_people_do() {
    let mut s = store();
    assert_eq!(
        names(&s, "", None),
        [
            "Barbell Squat",
            "Machine Chest Press",
            "Dumbbell Bench Press",
            "Plank",
            "Seated Cable Row",
            "Weighted Dip"
        ]
    );
    s.start_workout(None, 1).unwrap();
    s.add_exercises(vec!["row".into()]).unwrap();
    assert_eq!(
        names(&s, "", None)[..2],
        ["Seated Cable Row", "Barbell Squat"]
    );
    assert!(s.sync_catalog(CATALOG, KINDS, r#"["nope"]"#).is_err());
}
