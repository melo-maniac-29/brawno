mod common;
use common::*;
use fit_core::*;

const GOOD: &str = r#"{"format":1,"title":"Two days","author":"Ana","place":"gym","days":2,"routines":[
 {"name":"A","exercises":[
  {"id":"press","notes":"Slow","swaps":["machine"],"sets":[
    {"type":"warm-up","reps":[12,12],"rest":60},{"count":3,"reps":[8,12],"rest":90}]},
  {"id":"plank","sets":[{"count":2,"seconds":30,"rest":0}]}]},
 {"name":"B","exercises":[{"id":"row","sets":[{"count":2,"reps":[10,10],"rest":60}]}]}]}"#;

/// Takes a plan into use, its routines on the first days of the week.
fn take(s: &mut Store, routines: Vec<Routine>) -> Result<Vec<i64>> {
    let days = (0..7u32)
        .map(|i| ((i as usize) < routines.len()).then_some(i))
        .collect();
    let week = s.use_plan_week("Week".into(), routines, days, "2026-12-28".into())?;
    let week = s.weeks()?.into_iter().find(|w| w.id == week).unwrap();
    Ok(week.days.into_iter().flatten().collect())
}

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
    let ids = take(&mut s, plan.routines).unwrap();
    let names: Vec<_> = s.routines().unwrap().into_iter().map(|r| r.name).collect();
    assert_eq!(names, ["Upper", "A", "B"]);
    assert!(s.start_workout(Some(ids[0]), 1).is_ok());
}

#[test]
fn saving_a_plan_is_all_or_nothing() {
    let mut s = store();
    let mut routines = s.read_plan(GOOD).unwrap().routines;
    routines[1].name = " ".into();
    assert!(take(&mut s, routines).is_err());
    assert!(s.routines().unwrap().is_empty());
}

#[test]
fn a_plan_never_overwrites_a_routine() {
    let mut s = store();
    let mine = upper(&mut s);
    let mut routines = s.read_plan(GOOD).unwrap().routines;
    routines[0].id = mine;
    take(&mut s, routines).unwrap();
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

/// What a plan trains, roughly: biceps and triceps apart, so that they may follow each other.
fn group(muscle: &str) -> Option<&'static str> {
    Some(match muscle {
        "Chest" => "chest",
        "Lats" | "Upper Back" | "Lower Back" | "Traps" => "back",
        "Front Delts" | "Side Delts" | "Rear Delts" => "shoulders",
        "Biceps" => "biceps",
        "Triceps" => "triceps",
        "Quads" => "quads",
        "Glutes" | "Hamstrings" => "glutes",
        "Core" | "Obliques" => "core",
        _ => return None,
    })
}

/// The words for each group that a week must train, one of which its `about` says if it does not.
const WEEKLY: &[(&[&str], &str)] = &[
    (&["chest"], "chest"),
    (&["back"], "back"),
    (&["shoulders"], "shoulder"),
    (&["biceps", "triceps"], "arm"),
    (&["quads"], "leg"),
    (&["glutes"], "glute"),
    (&["core"], "core"),
];

/// Whether the exercise loads the legs and lower back heavily: a squat or a hinge with a barbell,
/// a barbell row held bent over, or a dumbbell squat, hinge or row in few enough reps to be heavy.
/// A row with the chest supported loads neither.
fn heavy_squat_or_hinge(e: &RoutineExercise) -> bool {
    const BARBELL: &[&str] = &[
        "barbell-squat",
        "front-squat",
        "pause-squat",
        "barbell-deadlift",
        "sumo-deadlift",
        "barbell-romanian-deadlift",
        "good-mornings",
        "barbell-bent-over-row",
    ];
    let id = e.exercise_id.as_str();
    let dumbbell = id.contains("dumbbell")
        && (id.ends_with("squat") || id.contains("deadlift") || id.contains("-row-"))
        && !id.contains("upright")
        && !id.contains("chest-supported");
    let heavy = |s: &&PlannedSet| {
        let top = s.reps_max.or(s.target.reps);
        s.set_type != SetType::WarmUp
            && (BARBELL.contains(&id) || dumbbell && top.is_some_and(|reps| reps <= 10))
    };
    e.sets.iter().filter(heavy).count() >= 3
}

#[test]
fn every_shipped_plan_is_valid_and_distinct() {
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
    let mut full_body = 0;
    for file in std::fs::read_dir(format!("{root}/plans")).unwrap() {
        let path = file.unwrap().path();
        let shown = path.display();
        let json = std::fs::read_to_string(&path).unwrap();
        s.check_plan(&json)
            .unwrap_or_else(|e| panic!("{shown}: {e:#}"));
        let plan = s.read_plan(&json).unwrap();
        let written = fit_plan::read(&json, |id| Some(s.exercise(id).ok()?.kind.is_timed()))
            .unwrap_or_else(|e| panic!("{shown}: {e:#}"));
        assert!(titles.insert(plan.title.clone()), "{shown}: title twice");
        assert!(!written.about.is_empty(), "{shown}: say who it is for");
        let mut names = std::collections::HashSet::new();
        // For each routine: the groups it trains at all, and those it trains hard.
        let mut trained = Vec::new();
        for r in &plan.routines {
            let name = &r.name;
            // Training is judged by the workout: a warm-up or a stretch trains nothing here.
            let work: Vec<_> = r
                .exercises
                .iter()
                .filter(|e| e.section == Section::Workout)
                .collect();
            assert!(work.len() >= 4, "{shown} {name}");
            assert!(names.insert(name), "{shown}: {name} twice");
            let lettered = name.split_whitespace().any(|w| w.len() == 1 && w != "a");
            assert!(
                !lettered && !name.to_lowercase().contains("short workout"),
                "{shown}: {name}"
            );
            let mut any = std::collections::HashSet::new();
            let mut sets = std::collections::HashMap::new();
            for e in &r.exercises {
                for id in e.alternatives.iter().chain([&e.exercise_id]) {
                    let equipment = s.exercise(id).unwrap().equipment;
                    let there: &[&str] = match plan.place {
                        Place::Gym => &[],
                        // The setup screen promises that no bench is needed.
                        Place::Dumbbells => &["Dumbbells", "No equipment"],
                        Place::None => &["No equipment"],
                    };
                    assert!(
                        there.is_empty() || equipment.iter().all(|q| there.contains(&q.as_str())),
                        "{shown}: {id} needs {equipment:?}"
                    );
                }
                if e.section != Section::Workout {
                    continue;
                }
                let muscles = s.exercise(&e.exercise_id).unwrap().muscles;
                any.extend(
                    muscles
                        .iter()
                        .filter(|m| m.share >= 0.45)
                        .filter_map(|m| group(&m.name)),
                );
                let main = muscles.iter().max_by(|a, b| a.share.total_cmp(&b.share));
                if let Some(group) = main.and_then(|m| group(&m.name)) {
                    let working = e.sets.iter().filter(|s| s.set_type != SetType::WarmUp);
                    *sets.entry(group).or_insert(0) += working.count();
                }
            }
            let hard: std::collections::HashSet<_> = sets
                .into_iter()
                .filter(|&(group, count)| group != "core" && count >= 4)
                .map(|(group, _)| group)
                .collect();
            trained.push((any, hard, work.iter().any(|e| heavy_squat_or_hinge(e))));
        }
        let week = written.week_days();
        if plan.routines.len() > 1 {
            assert_eq!(plan.routines.len() as i64, plan.days, "{shown}");
            full_body += usize::from(plan.routines.iter().any(|r| r.name.contains("Full body")));
            let about = written.about.to_lowercase();
            for (groups, word) in WEEKLY {
                let trains = trained
                    .iter()
                    .any(|(any, ..)| groups.iter().any(|g| any.contains(g)));
                assert!(
                    trains || about.contains(word),
                    "{shown}: nothing for {word}"
                );
            }
            for day in 0..7 {
                let (today, next) = (week[day], week[(day + 1) % 7]);
                let (Some(today), Some(next)) = (today, next) else {
                    continue;
                };
                let both: Vec<_> = trained[today as usize]
                    .1
                    .intersection(&trained[next as usize].1)
                    .collect();
                assert!(both.is_empty(), "{shown}: day {day} and the next: {both:?}");
                assert!(
                    !(trained[today as usize].2 && trained[next as usize].2),
                    "{shown}: heavy squat or hinge work on day {day} and the next"
                );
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
        assert!(
            !found.iter().any(|f| f.2 == routines),
            "{shown}: the same as another plan"
        );
        found.push((plan.place, plan.days, routines));
    }
    assert!(full_body <= 4, "{full_body} weeks of full body days");
    for place in [Place::Gym, Place::Dumbbells, Place::None] {
        for (days, least) in [(1, 7), (2, 1), (3, 1), (4, 1), (5, 1), (6, 1)] {
            let count = found.iter().filter(|f| (f.0, f.1) == (place, days)).count();
            assert!(count >= least, "{place:?} {days}: {count}");
        }
    }
}

const PUSH: &str = r#"{"format":1,"title":"T","place":"none","days":2,"routines":[
 {"name":"Push","exercises":[{"id":"press","sets":[{"reps":[5,5],"rest":60}]}]},
 {"name":"Pull","exercises":[{"id":"row","sets":[{"reps":[5,5],"rest":60}]}]}]}"#;

fn week_of(days: i64, week: &str) -> anyhow::Result<Vec<Option<u32>>> {
    let json = PUSH.replacen("\"days\":2", &format!("\"days\":{days}{week}"), 1);
    fit_plan::read_strictly(&json, |_| Some(false)).map(|p| p.week_days())
}

#[test]
fn a_week_is_the_one_written_or_spread_by_the_days() {
    let (a, b, r) = (Some(0), Some(1), None);
    for (days, week) in [
        (1, [a, r, r, r, r, r, r]),
        (2, [a, r, r, b, r, r, r]),
        (3, [a, r, b, r, a, r, r]),
        (4, [a, b, r, a, b, r, r]),
        (5, [a, b, a, b, a, r, r]),
        (6, [a, b, a, b, a, b, r]),
        (7, [a, b, a, b, a, b, a]),
    ] {
        assert_eq!(week_of(days, "").unwrap(), week, "{days} days");
    }
    let written = week_of(2, r#","week":[null,null,null,null,null,0,1]"#).unwrap();
    assert_eq!(written, [r, r, r, r, r, a, b]);
}

#[test]
fn days_and_a_week_that_disagree_are_refused() {
    let week = r#","week":[0,1,0,1,0,1,null]"#;
    let said = format!("{:#}", week_of(2, week).unwrap_err());
    assert!(said.contains("2 days") && said.contains('6'), "{said}");
    assert!(week_of(6, week).is_ok());
}

#[test]
fn a_week_that_makes_no_sense_is_refused() {
    for (week, reason) in [
        ("[0,1]", "7 days"),
        ("[0,1,null,null,null,null,null,null]", "7 days"),
        ("[0,2,1,null,null,null,null]", "no routine 2"),
        ("[0,0,null,null,null,null,null]", "Every routine"),
        ("[null,null,null,null,null,null,null]", "all rest"),
        ("[0,-1,1,null,null,null,null]", "not valid"),
    ] {
        let said = format!(
            "{:#}",
            week_of(2, &format!(",\"week\":{week}")).unwrap_err()
        );
        assert!(said.contains(reason), "{week}: {said}");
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
        week: vec![],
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
    take(&mut ben, again.routines).unwrap();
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

#[test]
fn a_plan_keeps_its_week_and_a_week_is_written() {
    let mut s = store();
    let spread = s.read_plan(GOOD).unwrap().week;
    assert_eq!(spread, [Some(0), None, None, Some(1), None, None, None]);
    let own = GOOD.replacen(
        "\"days\":2",
        "\"days\":3,\"week\":[null,1,0,null,null,null,1]",
        1,
    );
    let mut plan = s.read_plan(&own).unwrap();
    let week = vec![None, Some(1), Some(0), None, None, None, Some(1)];
    assert_eq!(plan.week, week);
    let written = s.write_plan(plan.clone()).unwrap();
    assert_eq!(s.read_plan(&written).unwrap().week, week);
    // A single routine is shared without one.
    plan.week = vec![];
    plan.routines.truncate(1);
    let written = s.write_plan(plan).unwrap();
    assert!(!written.contains("\"week\""), "{written}");
}

#[test]
fn a_plan_with_more_routines_than_days_is_written_and_read_again() {
    let mut s = store();
    let one_day = PUSH.replacen("\"days\":2", "\"days\":1", 1);
    let plan = s.read_plan(&one_day).unwrap();
    assert_eq!(plan.routines.len(), 2);
    let written = s.write_plan(plan.clone()).unwrap();
    assert_eq!(s.read_plan(&written).unwrap(), plan);
}

#[test]
fn exercises_noted_unseen_from_a_plan_go_again_unless_something_uses_them() {
    let id = "own:0123456789abcdef0123456789abcdef";
    let own = format!(
        r#""days":2,"exercises":[{{"id":"{id}","name":"Towel press","kind":"weight-reps","muscle":"Chest","movement":"press"}}]"#
    );
    let json = GOOD.replacen("\"days\":2", &own, 1).replacen(
        "\"id\":\"row\"",
        &format!("\"id\":\"{id}\""),
        1,
    );
    let mut s = store();
    let read = |s: &mut Store| s.read_plan(&json).unwrap().routines.remove(1);
    let unseen = read(&mut s).exercises[0].exercise_id.clone();
    let ids = [unseen.clone(), "press".to_string(), "no such".to_string()];
    s.forget_unseen(&ids).unwrap();
    assert!(s.exercise(&unseen).is_err());
    assert!(s.exercise("press").is_ok());
    // A workout that has it keeps it.
    let kept = read(&mut s);
    let id = kept.exercises[0].exercise_id.clone();
    s.start_unsaved(kept, 1).unwrap();
    s.forget_unseen(std::slice::from_ref(&id)).unwrap();
    assert!(s.exercise(&id).is_ok());
    // And so does being one's own to see.
    s.discard_workout().unwrap();
    let seen = read(&mut s);
    let id = seen.exercises[0].exercise_id.clone();
    s.keep_routine(seen.clone()).unwrap();
    let routine = s.routines().unwrap()[0].id;
    s.delete_routine(routine).unwrap();
    s.forget_unseen(std::slice::from_ref(&id)).unwrap();
    assert!(s.exercise(&id).is_ok());
}
