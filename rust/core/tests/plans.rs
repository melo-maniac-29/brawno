mod common;
use common::*;
use fit_core::*;

const GOOD: &str = r#"{"format":1,"title":"Two days","author":"Ana","place":"gym","days":2,"routines":[
 {"name":"A","exercises":[
  {"id":"press","notes":"Slow","swaps":["machine"],"sets":[
    {"type":"warm-up","reps":[12,12],"rest":60},{"count":3,"reps":[8,12],"rest":90}]},
  {"id":"plank","sets":[{"count":2,"seconds":30,"rest":0}]}]},
 {"name":"B","exercises":[{"id":"row","sets":[{"count":2,"reps":[10,10],"rest":60}]}]}]}"#;

fn refused(json: &str) -> String {
    format!("{:#}", store().read_plan(json).unwrap_err())
}

#[test]
fn a_plan_becomes_normal_routines() {
    let mut s = store();
    let plan = s.read_plan(GOOD).unwrap();
    assert_eq!(
        (plan.title.as_str(), plan.author.as_str(), plan.days),
        ("Two days", "Ana", 2)
    );
    assert_eq!(plan.place, Place::Gym);
    let press = &plan.routines[0].exercises[0];
    assert_eq!(press.alternatives, ["machine"]);
    assert_eq!(press.notes, "Slow");
    assert_eq!(press.sets.len(), 4);
    assert_eq!(press.sets[0].set_type, SetType::WarmUp);
    assert_eq!(press.sets[1].target.reps, Some(8));
    assert_eq!(press.sets[1].reps_max, Some(12));
    assert_eq!(press.sets[1].target.weight_grams, None);
    // "10 to 10" is just 10.
    assert_eq!(
        plan.routines[1].exercises[0].sets[0].reps_max, None,
        "a range of one number is not a range"
    );
    assert_eq!(
        plan.routines[0].exercises[1].sets[1].target.duration_s,
        Some(30)
    );

    upper(&mut s);
    let ids = s.save_plan(plan.routines).unwrap();
    let names: Vec<_> = s.routines().unwrap().into_iter().map(|r| r.name).collect();
    assert_eq!(names, ["Upper", "A", "B"]);
    assert!(s.start_workout(Some(ids[0]), 1).is_ok());
}

#[test]
fn saving_a_plan_is_all_or_nothing() {
    let mut s = store();
    let mut routines = s.read_plan(GOOD).unwrap().routines;
    routines[1].name = " ".into();
    assert!(s.save_plan(routines).is_err());
    assert!(s.routines().unwrap().is_empty());
}

#[test]
fn a_plan_never_overwrites_a_routine() {
    let mut s = store();
    let mine = upper(&mut s);
    let mut routines = s.read_plan(GOOD).unwrap().routines;
    routines[0].id = mine;
    s.save_plan(routines).unwrap();
    assert_eq!(s.routines().unwrap()[0].name, "Upper");
    assert_eq!(s.routines().unwrap().len(), 3);
}

#[test]
fn bad_plans_are_refused_with_a_reason() {
    for (from, to, reason) in [
        ("\"format\":1", "\"format\":2", "newer version"),
        ("\"days\":2", "\"days\":0", "days"),
        ("\"days\":2", "\"days\":8", "days"),
        ("\"title\":\"Two days\"", "\"title\":\" \"", "title"),
        ("\"id\":\"row\"", "\"id\":\"nope\"", "nope"),
        ("\"id\":\"row\"", "\"id\":\"custom:1\"", "custom:1"),
        ("[\"machine\"]", "[\"nope\"]", "nope"),
        ("\"reps\":[8,12]", "\"reps\":[12,8]", "reps"),
        ("\"reps\":[8,12]", "\"reps\":[0,12]", "reps"),
        ("\"reps\":[8,12]", "\"seconds\":30", "reps"),
        ("\"seconds\":30", "\"reps\":[5,5]", "time"),
        ("\"count\":3", "\"count\":0", "sets"),
        ("\"count\":3", "\"count\":4000000000", "sets"),
        ("\"rest\":90", "\"rest\":-1", "rest"),
        ("\"rest\":90", "\"rset\":90", "rest"),
    ] {
        let changed = GOOD.replacen(from, to, 1);
        assert_ne!(changed, GOOD, "{from}");
        let said = refused(&changed);
        assert!(said.contains(reason), "{to}: {said}");
    }
    assert!(refused("not json").contains("not valid"));
    assert!(refused(&" ".repeat(300_000)).contains("too large"));
}

#[test]
fn a_new_extra_field_opens_in_the_app_but_not_for_publishing() {
    let newer = GOOD.replacen("\"days\":2", "\"days\":2,\"level\":\"hard\"", 1);
    assert_eq!(store().read_plan(&newer).unwrap().days, 2);
    let said = store().check_plan(&newer).unwrap_err().to_string();
    assert!(said.contains("level"), "{said}");
    assert!(store().check_plan(GOOD).is_ok());
}

#[test]
fn every_shipped_plan_is_valid_and_every_choice_has_several() {
    let root = concat!(env!("CARGO_MANIFEST_DIR"), "/../../assets");
    let read = |p: &str| std::fs::read_to_string(format!("{root}/{p}")).unwrap();
    let mut s = Store::open(":memory:").unwrap();
    s.sync_catalog(
        &read("catalog.json"),
        &read("kinds.json"),
        &read("common.json"),
    )
    .unwrap();
    let mut titles = std::collections::HashSet::new();
    let mut found: Vec<(Place, i64, String)> = Vec::new();
    for file in std::fs::read_dir(format!("{root}/plans")).unwrap() {
        let path = file.unwrap().path();
        let shown = path.display();
        let json = std::fs::read_to_string(&path).unwrap();
        s.check_plan(&json)
            .unwrap_or_else(|e| panic!("{shown}: {e:#}"));
        let plan = s.read_plan(&json).unwrap();
        // Lists show the place and days below the title, so it only has to differ among these.
        let title = format!("{:?} {} {}", plan.place, plan.days, plan.title);
        assert!(titles.insert(title), "{shown}: title twice");
        for r in &plan.routines {
            assert!(r.exercises.len() >= 4, "{shown} {}", r.name);
            // A rough guard: the place does not have these.
            let missing: &[&str] = match plan.place {
                Place::Gym => &[],
                Place::Dumbbells => &["barbell", "machine", "cable", "bench", "pull-up"],
                Place::None => &[
                    "barbell", "dumbbell", "machine", "cable", "bench", "pull-up",
                ],
            };
            for e in &r.exercises {
                for word in missing {
                    assert!(!e.exercise_id.contains(word), "{shown}: {}", e.exercise_id);
                }
            }
        }
        // Names aside: the same exercises and sets in the same order are the same plan.
        let routines = format!(
            "{:?}",
            plan.routines
                .iter()
                .map(|r| &r.exercises)
                .collect::<Vec<_>>()
        );
        let twin = (plan.place, plan.days, routines);
        assert!(!found.contains(&twin), "{shown}: the same as another plan");
        found.push(twin);
    }
    for place in [Place::Gym, Place::Dumbbells, Place::None] {
        for (days, least) in [(1, 1), (2, 3), (3, 3), (4, 3), (5, 2), (6, 2)] {
            let count = found.iter().filter(|f| (f.0, f.1) == (place, days)).count();
            assert!(count >= least, "{place:?} {days}: {count}");
        }
    }
}

fn own_exercise(s: &mut Store, name: &str) -> String {
    let new = NewExercise {
        name: name.into(),
        kind: Kind::WeightReps,
        muscle: "Chest".into(),
        clip_id: Some("press".into()),
    };
    s.create_exercise(new).unwrap().id
}

/// Everything the file is about, from saved routines.
fn shared(s: &Store) -> String {
    let plan = Plan {
        title: "Mine".into(),
        about: String::new(),
        author: String::new(),
        place: Place::Gym,
        days: 2,
        routines: s.routines().unwrap(),
    };
    s.write_plan(plan).unwrap()
}

#[test]
fn a_written_plan_reads_back_the_same_without_weights() {
    let mut s = store();
    let plan = s.read_plan(GOOD).unwrap();
    let json = s.write_plan(plan.clone()).unwrap();
    assert_eq!(s.read_plan(&json).unwrap(), plan);

    upper(&mut s);
    let json = shared(&s);
    assert!(!json.contains("weight"), "{json}");
    let set = &s.read_plan(&json).unwrap().routines[0].exercises[0].sets[0];
    assert_eq!((set.target.reps, set.target.weight_grams), (Some(10), None));
}

#[test]
fn own_exercises_travel_with_the_plan() {
    let mut ana = store();
    let mine = own_exercise(&mut ana, "Towel press");
    let mut e = item("row", vec![plan(kg(20, 10))]);
    e.alternatives = vec![mine.clone()];
    ana.save_routine(routine("A", vec![item(&mine, vec![plan(kg(20, 10))]), e]))
        .unwrap();
    let json = shared(&ana);
    assert!(ana.check_plan(&json).is_ok());

    let mut ben = store();
    // Ben already has another exercise, so the plain numbers would clash.
    own_exercise(&mut ben, "Something else");
    let read = ben.read_plan(&json).unwrap();
    let id = read.routines[0].exercises[0].exercise_id.clone();
    assert_eq!(read.routines[0].exercises[1].alternatives[0], id);
    let got = ben.exercise(&id).unwrap();
    assert_eq!(
        (got.name.as_str(), got.clip_id.as_deref()),
        ("Towel press", Some("press"))
    );
    // Only looking at it leaves nothing in the library.
    assert!(ben.exercises("towel", None).unwrap().is_empty());
    // Looking or saving twice does not make a second one.
    let again = ben.read_plan(&json).unwrap();
    assert_eq!(again, read);
    ben.save_plan(again.routines).unwrap();
    assert_eq!(ben.exercises("towel", None).unwrap().len(), 1);
    // And it goes back to Ana as her own exercise.
    let back = ana.read_plan(&shared(&ben)).unwrap();
    assert_eq!(back.routines[0].exercises[0].exercise_id, mine);
    assert_eq!(ana.exercises("towel", None).unwrap().len(), 1);
}

#[test]
fn bad_own_exercises_are_refused() {
    let id = "own:0123456789abcdef0123456789abcdef";
    let own = format!(
        r#""days":2,"exercises":[{{"id":"{id}","name":"Towel press","kind":"weight-reps","muscle":"Chest","movement":"press"}}]"#
    );
    let good = GOOD.replacen("\"days\":2", &own, 1).replacen(
        "\"id\":\"row\"",
        &format!("\"id\":\"{id}\""),
        1,
    );
    assert!(store().read_plan(&good).is_ok());
    for (from, to, reason) in [
        ("own:0123", "own:012", "valid id"),
        ("Towel press", " ", "name"),
        ("Towel press", "Press \u{202e}", "cannot be shown"),
        ("\"Chest\"", "\"Wings\"", "Wings"),
        ("\"movement\":\"press\"", "\"movement\":\"nope\"", "nope"),
        ("weight-reps", "levitation", "levitation"),
    ] {
        let changed = good.replacen(from, to, 1);
        assert_ne!(changed, good, "{from}");
        let said = refused(&changed);
        assert!(said.contains(reason), "{to}: {said}");
    }
}

#[test]
fn a_backup_is_told_apart_from_a_bad_plan() {
    let mut s = store();
    upper(&mut s);
    let backup = s.write_backup(1).unwrap();
    // Most are larger than a plan may be: the reason is still that it is a backup.
    let large = format!("{}{}", backup, " ".repeat(300_000));
    for file in [&backup, &large] {
        assert_eq!(
            refused(file),
            "This is a backup, not a plan. Restore it from Settings."
        );
    }
    assert!(refused(r#"{"workouts":[]}"#).contains("not valid"));
    assert!(refused("[1,2]").contains("not valid"));
}
