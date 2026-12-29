#![allow(dead_code)]
use fit_core::*;

pub const CATALOG: &str = r#"[
 {"id":"press","name":"Dumbbell Bench Press","muscles":[{"name":"Chest","share":1.0},{"name":"Triceps","share":0.5}],"mistakes":[{"id":"elbows","label":"Elbows flare out","region":"elbows"}]},
 {"id":"machine","name":"Machine Chest Press","muscles":[{"name":"Chest","share":1.0}],"mistakes":[]},
 {"id":"row","name":"Seated Cable Row","muscles":[{"name":"Biceps","share":0.4},{"name":"Upper Back","share":1.0}],"mistakes":[]},
 {"id":"squat","name":"Barbell Squat","equipment":["Barbell"],"muscles":[{"name":"Quads","share":1.0}],"mistakes":[]},
 {"id":"plank","name":"Plank","muscles":[{"name":"Core","share":1.0}],"mistakes":[]},
 {"id":"dip","name":"Weighted Dip","muscles":[{"name":"Chest","share":1.0}],"mistakes":[]}]"#;
pub const KINDS: &str = r#"{"plank":"Duration","dip":"BodyweightAdded"}"#;
/// The first by name comes last here, so an order by name would show.
pub const COMMON: &str = r#"["squat","machine"]"#;

pub fn store() -> Store {
    let mut s = Store::open(":memory:").unwrap();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    s
}
pub fn kg(kg: i64, reps: i64) -> Values {
    Values {
        weight_grams: Some(kg * 1000),
        reps: Some(reps),
        ..Default::default()
    }
}
pub fn plan(target: Values) -> PlannedSet {
    PlannedSet {
        set_type: SetType::Normal,
        target,
        reps_max: None,
        rest_s: 90,
    }
}
pub fn item(id: &str, sets: Vec<PlannedSet>) -> RoutineExercise {
    RoutineExercise {
        exercise_id: id.into(),
        section: Section::Workout,
        notes: String::new(),
        sets,
        alternatives: vec![],
    }
}
pub fn routine(name: &str, exercises: Vec<RoutineExercise>) -> Routine {
    Routine {
        id: 0,
        name: name.into(),
        exercises,
    }
}
/// Press 3 sets and row 2 sets, all with targets.
pub fn upper(s: &mut Store) -> i64 {
    s.save_routine(routine(
        "Upper",
        vec![
            item(
                "press",
                vec![plan(kg(20, 10)), plan(kg(20, 10)), plan(kg(20, 8))],
            ),
            item("row", vec![plan(kg(40, 12)), plan(kg(40, 12))]),
        ],
    ))
    .unwrap()
}
/// Ticks every set and finishes.
pub fn finish_all(s: &mut Store, end: i64) -> i64 {
    let w = s.active_workout().unwrap().unwrap();
    for e in &w.exercises {
        for set in &e.sets {
            s.complete_set(set.id, end - 1).unwrap();
        }
    }
    s.finish_workout(w.name.clone(), String::new(), end, false)
        .unwrap()
}
