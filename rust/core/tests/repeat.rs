//! "Do it again": a new workout from a finished one.
mod common;

use common::*;
use fit_core::*;

fn sets(w: &Workout, e: usize) -> Vec<(SetType, Values, i64)> {
    let of = &w.exercises[e].sets;
    of.iter()
        .map(|s| (s.set_type, s.values.clone(), s.rest_s))
        .collect()
}

#[test]
fn takes_exercises_set_types_rests_and_notes() {
    let mut s = store();
    let warm_up = PlannedSet {
        set_type: SetType::WarmUp,
        rest_s: 30,
        ..plan(kg(10, 12))
    };
    let mut press = item("press", vec![warm_up, plan(kg(20, 10))]);
    press.notes = "Seat 4".into();
    press.alternatives = vec!["machine".into()];
    let id = s
        .save_routine(routine(
            "Upper",
            vec![press, item("row", vec![plan(kg(40, 12))])],
        ))
        .unwrap();
    s.start_workout(Some(id), 1).unwrap();
    let old = finish_all(&mut s, 100);
    // The routine has changed since; the workout done counts.
    s.delete_routine(id).unwrap();

    let w = s.repeat_workout(old, 200).unwrap();
    assert_eq!(w.name, "Upper");
    assert_eq!((w.started_ms, w.ended_ms), (200, None));
    assert_eq!(w.notes, "");
    let ids: Vec<&str> = w.exercises.iter().map(|e| e.exercise.id.as_str()).collect();
    assert_eq!(ids, ["press", "row"]);
    assert_eq!(w.exercises[0].notes, "Seat 4");
    assert_eq!(w.exercises[0].alternatives, ["machine"]);
    assert_eq!(
        sets(&w, 0),
        [
            (SetType::WarmUp, kg(10, 12), 30),
            (SetType::Normal, kg(20, 10), 90)
        ]
    );
    assert!(w
        .exercises
        .iter()
        .flat_map(|e| &e.sets)
        .all(|s| s.done_at_ms.is_none()));
    assert_eq!(w.current_set, Some(w.exercises[0].sets[0].id));
}

#[test]
fn values_are_those_of_last_time_and_gaps_come_from_the_workout_repeated() {
    let mut s = store();
    s.add_values_workout(&[kg(20, 10), kg(20, 8)], 1);
    let old = s.workouts(None, 1).unwrap()[0].id;
    s.add_values_workout(&[kg(25, 6)], 100);

    let w = s.repeat_workout(old, 200).unwrap();
    let values: Vec<Values> = w.exercises[0]
        .sets
        .iter()
        .map(|s| s.values.clone())
        .collect();
    assert_eq!(values, [kg(25, 6), kg(20, 8)]);
}

#[test]
fn counts_as_the_routine_it_came_from_and_never_rewrites_it() {
    let mut s = store();
    let a = upper(&mut s);
    let b = upper(&mut s);
    s.start_workout(Some(a), 1).unwrap();
    let old = finish_all(&mut s, 100);
    s.start_workout(Some(b), 200).unwrap();
    finish_all(&mut s, 300);
    assert_eq!(s.next_routine().unwrap(), Some(a));

    s.repeat_workout(old, 400).unwrap();
    assert_eq!(s.active_routine().unwrap(), Some(a));
    let w = s.active_workout().unwrap().unwrap();
    s.add_set(w.exercises[0].id).unwrap();
    assert!(!s.finish_check().unwrap().routine_changed);
    finish_all(&mut s, 500);
    assert_eq!(s.next_routine().unwrap(), Some(b));
    assert_eq!(s.active_routine().unwrap(), None);
}

#[test]
fn refused_while_a_workout_runs_or_for_one_that_is_not_finished() {
    let mut s = store();
    s.add_values_workout(&[kg(20, 10)], 1);
    let old = s.workouts(None, 1).unwrap()[0].id;
    let running = s.start_workout(None, 100).unwrap();

    let error = s.repeat_workout(old, 200).unwrap_err().to_string();
    assert_eq!(error, "A workout is already running");
    assert_eq!(s.active_workout().unwrap().unwrap().id, running.id);
    s.discard_workout().unwrap();
    assert!(s.repeat_workout(running.id, 200).is_err());
    assert!(s.repeat_workout(999, 200).is_err());
    assert!(s.active_workout().unwrap().is_none());
}

trait Add {
    /// A finished workout with these press sets.
    fn add_values_workout(&mut self, values: &[Values], at: i64);
}

impl Add for Store {
    fn add_values_workout(&mut self, values: &[Values], at: i64) {
        self.start_workout(None, at).unwrap();
        let w = self.add_exercises(vec!["press".into()]).unwrap();
        for (i, value) in values.iter().enumerate() {
            let set = w.exercises[0].sets[i].id;
            self.set_values(set, value.clone()).unwrap();
            self.complete_set(set, at + 1).unwrap();
        }
        self.finish_workout("Press".into(), "Felt good".into(), at + 2, false)
            .unwrap();
    }
}
