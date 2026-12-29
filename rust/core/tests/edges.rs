mod common;
use common::*;
use fit_core::*;

fn shape(w: &Workout) -> Vec<(&str, usize)> {
    w.exercises
        .iter()
        .map(|e| (e.exercise.id.as_str(), e.sets.len()))
        .collect()
}

/// A running workout of the Upper routine with the first press set done.
fn one_done(s: &mut Store) -> (i64, Workout) {
    let r = upper(s);
    let w = s.start_workout(Some(r), 10).unwrap();
    let w = s.complete_set(w.exercises[0].sets[0].id, 20).unwrap();
    (r, w)
}

#[test]
fn replacing_an_exercise_with_done_sets_is_refused() {
    let mut s = store();
    let (_, w) = one_done(&mut s);
    assert!(s
        .replace_exercise(w.exercises[0].id, "machine".into())
        .is_err());
    assert_eq!(s.active_workout().unwrap().unwrap(), w);
}

#[test]
fn values_of_a_finished_workout_cannot_be_set() {
    let mut s = store();
    let (_, w) = one_done(&mut s);
    let id = w.exercises[0].sets[0].id;
    s.finish_workout("x".into(), "".into(), 30, false).unwrap();
    assert!(s.set_values(id, kg(1, 1)).is_err());
    // Nor while another workout is running.
    s.start_workout(None, 40).unwrap();
    assert!(s.set_values(id, kg(1, 1)).is_err());
    assert_eq!(
        s.workout(w.id).unwrap().exercises[0].sets[0].values,
        kg(20, 10)
    );
}

#[test]
fn the_running_workout_cannot_be_edited_or_deleted_as_a_past_one() {
    let mut s = store();
    let (_, w) = one_done(&mut s);
    assert!(s.edit_workout(w.clone()).is_err());
    assert!(s.delete_workout(w.id).is_err());
    assert_eq!(s.active_workout().unwrap().unwrap(), w);
}

#[test]
fn swapping_twice_in_a_row() {
    let mut s = store();
    let (_, w) = one_done(&mut s);
    let w = s
        .swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    let w = s.swap_exercise(w.exercises[1].id, "dip".into()).unwrap();
    assert_eq!(shape(&w), [("press", 1), ("dip", 2), ("row", 2)]);
    // Back again: still the same planned exercise, so nothing about the routine changed,
    // and the halves are one row.
    let w = s.swap_exercise(w.exercises[1].id, "press".into()).unwrap();
    assert_eq!(shape(&w), [("press", 3), ("row", 2)]);
    assert!(!s.finish_check().unwrap().routine_changed);
}

#[test]
fn swapping_to_the_same_exercise_changes_nothing() {
    let mut s = store();
    let (_, w) = one_done(&mut s);
    let same = s.swap_exercise(w.exercises[0].id, "press".into()).unwrap();
    assert_eq!(same, w);
}

#[test]
fn updating_the_routine_after_a_swap_with_a_done_set_on_the_new_exercise() {
    let mut s = store();
    let (r, w) = one_done(&mut s);
    let w = s
        .swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    let id = w.exercises[1].sets[0].id;
    s.set_values(id, kg(55, 7)).unwrap();
    s.complete_set(id, 30).unwrap();
    s.add_set(w.exercises[1].id).unwrap();
    s.finish_workout("x".into(), "".into(), 40, true).unwrap();
    let routine = &s.routines().unwrap()[0];
    assert_eq!(routine.id, r);
    let ids: Vec<&str> = routine
        .exercises
        .iter()
        .map(|e| e.exercise_id.as_str())
        .collect();
    assert_eq!(ids, ["press", "row"]);
    let targets: Vec<Values> = routine.exercises[0]
        .sets
        .iter()
        .map(|x| x.target.clone())
        .collect();
    // The three planned targets stay; only the added set comes from what was on screen.
    assert_eq!(targets[..3], [kg(20, 10), kg(20, 10), kg(20, 8)]);
    assert_eq!(targets.len(), 4);
}

#[test]
fn replacing_after_a_swap_takes_only_that_row_out_of_the_plan() {
    let mut s = store();
    let (_, w) = one_done(&mut s);
    let w = s
        .swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    s.replace_exercise(w.exercises[1].id, "dip".into()).unwrap();
    s.finish_workout("x".into(), "".into(), 40, true).unwrap();
    let ids: Vec<String> = s.routines().unwrap()[0]
        .exercises
        .iter()
        .map(|e| e.exercise_id.clone())
        .collect();
    // Dip had no done set, but it is now part of the routine; press keeps its own slot.
    assert_eq!(ids, ["press", "dip", "row"]);
}

#[test]
fn a_routine_edited_during_the_workout_is_not_overwritten() {
    let mut s = store();
    let (r, w) = one_done(&mut s);
    s.add_set(w.exercises[0].id).unwrap();
    let new = Routine {
        id: r,
        ..routine("Mine", vec![item("squat", vec![plan(kg(1, 1))])])
    };
    s.save_routine(new.clone()).unwrap();
    s.finish_workout("x".into(), "".into(), 40, true).unwrap();
    assert_eq!(s.routines().unwrap(), [new]);
}

#[test]
fn an_end_before_the_start_is_moved_to_the_start() {
    let mut s = store();
    one_done(&mut s);
    let id = s.finish_workout("  ".into(), "".into(), 3, false).unwrap();
    let w = s.workout(id).unwrap();
    assert_eq!((w.name.as_str(), w.ended_ms), ("Workout", Some(10)));
}

#[test]
fn doing_the_last_set_ends_the_rest() {
    let mut s = store();
    let (_, w) = one_done(&mut s);
    assert!(w.rest.is_some());
    let mut last = w.clone();
    for set in w.exercises.iter().flat_map(|e| &e.sets).skip(1) {
        last = s.complete_set(set.id, 30).unwrap();
    }
    assert_eq!(last.rest, None);
    assert_eq!(last.current_set, Some(w.exercises[1].sets[1].id));
}

#[test]
fn removed_ids_are_not_reused() {
    let mut s = store();
    let (_, w) = one_done(&mut s);
    let gone = w.exercises[1].sets[1].id;
    s.remove_set(gone).unwrap();
    let w = s.add_set(w.exercises[1].id).unwrap();
    assert!(w.exercises[1].sets[1].id > gone);
}

#[test]
fn an_exercise_used_only_as_an_alternative_is_hidden() {
    let mut s = store();
    let custom = s
        .create_exercise(NewExercise {
            name: "Low cable".into(),
            kind: Kind::WeightReps,
            muscle: "Chest".into(),
            clip_id: None,
        })
        .unwrap();
    let mut press = item("press", vec![]);
    press.alternatives = vec![custom.id.clone()];
    s.save_routine(routine("A", vec![press])).unwrap();
    s.delete_exercise(&custom.id).unwrap();
    assert!(s.exercise(&custom.id).is_ok());
}
