//! What the core answers about progress: You, body parts, look back, bests, stuck and rest.
mod common;
use common::*;
use fit_core::*;

const DAY: i64 = 86_400_000;

/// One finished workout with these done sets of one exercise.
fn session(s: &mut Store, start: i64, id: &str, sets: &[Values]) -> i64 {
    s.start_workout(None, start).unwrap();
    let mut w = s.add_exercises(vec![id.into()]).unwrap();
    let row = w.exercises[0].id;
    while w.exercises[0].sets.len() < sets.len() {
        w = s.add_set(row).unwrap();
    }
    while w.exercises[0].sets.len() > sets.len() {
        let last = w.exercises[0].sets.last().unwrap().id;
        w = s.remove_set(last).unwrap();
    }
    for (i, values) in sets.iter().enumerate() {
        s.set_values(w.exercises[0].sets[i].id, values.clone())
            .unwrap();
    }
    finish_all(s, start + 60_000)
}

#[test]
fn a_point_says_how_often_its_heaviest_weight_was_lifted() {
    let mut s = store();
    session(&mut s, DAY, "press", &[kg(30, 12), kg(40, 6), kg(40, 8)]);
    let p = s.exercise_progress("press", 0).unwrap();
    assert_eq!(
        (p[0].weight_grams, p[0].weight_reps),
        (Some(40_000), Some(8))
    );
    assert_eq!(p[0].reps, Some(12));
}
