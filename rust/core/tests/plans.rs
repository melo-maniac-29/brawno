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
fn every_shipped_plan_is_valid_and_every_choice_has_one() {
    let root = concat!(env!("CARGO_MANIFEST_DIR"), "/../../assets");
    let read = |p: &str| std::fs::read_to_string(format!("{root}/{p}")).unwrap();
    let mut s = Store::open(":memory:").unwrap();
    s.sync_catalog(
        &read("catalog.json"),
        &read("kinds.json"),
        &read("common.json"),
    )
    .unwrap();
    let mut found = Vec::new();
    for file in std::fs::read_dir(format!("{root}/plans")).unwrap() {
        let path = file.unwrap().path();
        let plan = s
            .check_plan(&std::fs::read_to_string(&path).unwrap())
            .unwrap_or_else(|e| panic!("{}: {e:#}", path.display()));
        for r in &plan.routines {
            assert!(r.exercises.len() >= 4, "{} {}", path.display(), r.name);
        }
        found.push((plan.place, plan.days));
    }
    for place in [Place::Gym, Place::Dumbbells, Place::None] {
        for days in 1..=6 {
            assert!(found.contains(&(place, days)), "{place:?} {days}");
        }
    }
}
