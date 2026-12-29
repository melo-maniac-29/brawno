mod common;
use common::*;
use fit_core::*;

#[test]
fn recent_limits_unique_exercises_and_breaks_finish_time_ties_by_id() {
    let mut s = store();
    assert!(s.recent_exercise_ids(3).unwrap().is_empty());
    let id = upper(&mut s);
    s.start_workout(Some(id), 1).unwrap();
    finish_all(&mut s, 10);
    assert_eq!(s.recent_exercise_ids(3).unwrap(), ["press", "row"]);
    assert_eq!(s.recent_exercise_ids(1).unwrap(), ["press"]);
    assert!(s.recent_exercise_ids(0).unwrap().is_empty());
}

fn shape(w: &[RoutineExercise]) -> Vec<(String, usize)> {
    w.iter()
        .map(|e| (e.exercise_id.clone(), e.sets.len()))
        .collect()
}
fn get(s: &Store, id: i64) -> Routine {
    s.routines()
        .unwrap()
        .into_iter()
        .find(|r| r.id == id)
        .unwrap()
}

#[test]
fn next_routine_follows_the_last_one_and_wraps() {
    let mut s = store();
    assert_eq!(s.next_routine().unwrap(), None);
    let a = upper(&mut s);
    let b = s
        .save_routine(routine("Legs", vec![item("squat", vec![plan(kg(60, 5))])]))
        .unwrap();
    assert_eq!(s.next_routine().unwrap(), Some(a));
    s.start_workout(Some(a), 1).unwrap();
    finish_all(&mut s, 10);
    assert_eq!(s.next_routine().unwrap(), Some(b));
    s.start_workout(Some(b), 20).unwrap();
    finish_all(&mut s, 30);
    assert_eq!(s.next_routine().unwrap(), Some(a));
    s.delete_routine(b).unwrap();
    assert_eq!(s.next_routine().unwrap(), Some(a));
}

#[test]
fn a_deleted_last_routine_means_the_first_one() {
    let mut s = store();
    let a = upper(&mut s);
    let b = s.duplicate_routine(a).unwrap();
    let c = s.duplicate_routine(a).unwrap();
    s.start_workout(Some(b), 1).unwrap();
    finish_all(&mut s, 10);
    s.start_workout(Some(c), 20).unwrap();
    finish_all(&mut s, 30);
    s.delete_routine(c).unwrap();
    assert_eq!(s.next_routine().unwrap(), Some(a));
}

#[test]
fn routine_names_and_order() {
    let mut s = store();
    assert!(s.save_routine(routine(" ", vec![])).is_err());
    let a = upper(&mut s);
    let b = s.duplicate_routine(a).unwrap();
    assert_eq!(get(&s, b).name, "Upper copy");
    assert_eq!(shape(&get(&s, b).exercises), shape(&get(&s, a).exercises));
    s.move_routine(b, 0).unwrap();
    assert_eq!(s.routines().unwrap()[0].id, b);
}

#[test]
fn saved_routine_reads_back_the_same() {
    let mut s = store();
    let mut r = routine(
        "A",
        vec![RoutineExercise {
            exercise_id: "press".into(),
            notes: "slow".into(),
            alternatives: vec!["machine".into(), "dip".into()],
            sets: vec![PlannedSet {
                set_type: SetType::WarmUp,
                target: kg(10, 8),
                reps_max: Some(12),
                rest_s: 0,
            }],
        }],
    );
    r.id = s.save_routine(r.clone()).unwrap();
    assert_eq!(get(&s, r.id), r);
}

#[test]
fn changing_a_routine_never_touches_workouts() {
    let mut s = store();
    let a = upper(&mut s);
    s.start_workout(Some(a), 1).unwrap();
    let past = finish_all(&mut s, 10);
    let active = s.start_workout(Some(a), 20).unwrap();
    let old = s.workout(past).unwrap();
    s.save_routine(Routine {
        id: a,
        ..routine("Other", vec![item("squat", vec![plan(kg(1, 1))])])
    })
    .unwrap();
    assert_eq!(s.active_workout().unwrap().unwrap(), active);
    s.delete_routine(a).unwrap();
    assert_eq!(s.active_workout().unwrap().unwrap(), active);
    assert_eq!(s.workout(past).unwrap(), old);
    assert!(!s.finish_check().unwrap().routine_changed);
}

#[test]
fn different_weight_or_a_swap_is_not_a_routine_change() {
    let mut s = store();
    let a = upper(&mut s);
    let w = s.start_workout(Some(a), 1).unwrap();
    s.set_values(w.exercises[0].sets[0].id, kg(99, 1)).unwrap();
    s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    s.swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    assert_eq!(
        s.finish_check().unwrap(),
        FinishCheck {
            done: 1,
            undone: 4,
            routine_changed: false
        }
    );
}

#[test]
fn structure_changes_are_routine_changes() {
    let edits: [fn(&mut Store, &Workout); 5] = [
        |s, w| drop(s.add_set(w.exercises[0].id).unwrap()),
        |s, w| drop(s.remove_set(w.exercises[0].sets[0].id).unwrap()),
        |s, w| {
            drop(
                s.replace_exercise(w.exercises[0].id, "machine".into())
                    .unwrap(),
            )
        },
        |s, w| drop(s.move_exercise(w.exercises[1].id, 0).unwrap()),
        |s, _| drop(s.add_exercises(vec!["squat".into()]).unwrap()),
    ];
    for (i, edit) in edits.iter().enumerate() {
        let mut s = store();
        let a = upper(&mut s);
        let w = s.start_workout(Some(a), 1).unwrap();
        edit(&mut s, &w);
        assert!(s.finish_check().unwrap().routine_changed, "edit {i}");
    }
}

#[test]
fn updating_the_routine_keeps_existing_targets() {
    let mut s = store();
    let a = upper(&mut s);
    let w = s.start_workout(Some(a), 1).unwrap();
    s.set_values(w.exercises[0].sets[0].id, kg(99, 1)).unwrap();
    s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    s.swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    s.remove_set(w.exercises[1].sets[0].id).unwrap();
    s.add_exercises(vec!["squat".into()]).unwrap();
    s.finish_workout("Upper".into(), "".into(), 50, true)
        .unwrap();
    let r = get(&s, a);
    assert_eq!(
        shape(&r.exercises),
        [("press".into(), 3), ("row".into(), 1), ("squat".into(), 3)]
    );
    assert_eq!(r.exercises[0].sets[0].target, kg(20, 10));
}

#[test]
fn finishing_drops_undone_sets_and_needs_one_done() {
    let mut s = store();
    let a = upper(&mut s);
    let w = s.start_workout(Some(a), 1).unwrap();
    assert!(s.finish_workout("x".into(), "".into(), 5, false).is_err());
    s.complete_set(w.exercises[0].sets[1].id, 2).unwrap();
    let id = s
        .finish_workout("Push".into(), "good".into(), 50, false)
        .unwrap();
    assert!(s.active_workout().unwrap().is_none());
    let done = s.workout(id).unwrap();
    assert_eq!(
        (done.name.as_str(), done.notes.as_str(), done.ended_ms),
        ("Push", "good", Some(50))
    );
    assert_eq!(done.exercises.len(), 1);
    assert_eq!(done.exercises[0].sets.len(), 1);
    assert!(done.rest.is_none());
}

#[test]
fn discarding_removes_only_the_active_workout() {
    let mut s = store();
    let a = upper(&mut s);
    s.start_workout(Some(a), 1).unwrap();
    finish_all(&mut s, 10);
    s.start_workout(Some(a), 20).unwrap();
    s.discard_workout().unwrap();
    assert!(s.active_workout().unwrap().is_none());
    assert_eq!(s.workouts(None, 10).unwrap().len(), 1);
}

#[test]
fn history_is_newest_first_and_pages() {
    let mut s = store();
    let a = upper(&mut s);
    for t in [100, 200, 300] {
        s.start_workout(Some(a), t).unwrap();
        finish_all(&mut s, t + 50);
    }
    s.start_workout(Some(a), 900).unwrap();
    let starts = |v: Vec<WorkoutSummary>| v.iter().map(|w| w.started_ms).collect::<Vec<_>>();
    assert_eq!(starts(s.workouts(None, 2).unwrap()), [300, 200]);
    assert_eq!(starts(s.workouts(Some((200, 0)), 2).unwrap()), [100]);
    assert_eq!(starts(s.workouts_between(100, 300).unwrap()), [200, 100]);
    let one = &s.workouts(None, 1).unwrap()[0];
    assert_eq!(
        (one.sets, one.exercise_ids.clone()),
        (5, vec!["press".to_string(), "row".to_string()])
    );
    let h = s.exercise_history("press", None, 2).unwrap();
    assert_eq!(h.len(), 2);
    assert_eq!(
        (h[0].started_ms, h[0].sets.clone()),
        (300, vec![kg(20, 10), kg(20, 10), kg(20, 8)])
    );
}

#[test]
fn paging_keeps_workouts_that_started_in_the_same_millisecond() {
    let mut s = store();
    let a = upper(&mut s);
    let made: Vec<i64> = [100, 200, 200, 200, 300]
        .into_iter()
        .map(|t| {
            s.start_workout(Some(a), t).unwrap();
            finish_all(&mut s, t + 50)
        })
        .collect();
    let mut seen = Vec::new();
    let mut last: Option<WorkoutSummary> = None;
    loop {
        let page = s
            .workouts(last.as_ref().map(|w| (w.started_ms, w.id)), 2)
            .unwrap();
        seen.extend(page.iter().map(|w| w.id));
        match page.last() {
            Some(w) => last = Some(w.clone()),
            None => break,
        }
    }
    assert_eq!(seen, made.into_iter().rev().collect::<Vec<_>>());
}

#[test]
fn past_workouts_can_be_edited_and_deleted() {
    let mut s = store();
    let a = upper(&mut s);
    s.start_workout(Some(a), 1).unwrap();
    let id = finish_all(&mut s, 10);
    let mut w = s.workout(id).unwrap();
    w.name = "Morning".into();
    w.exercises[0].sets[0].values = kg(21, 11);
    w.exercises[0].sets.pop();
    w.exercises.pop();
    s.edit_workout(w).unwrap();
    let w = s.workout(id).unwrap();
    assert_eq!(w.name, "Morning");
    assert_eq!(w.exercises.len(), 1);
    assert_eq!(
        w.exercises[0]
            .sets
            .iter()
            .map(|x| x.values.clone())
            .collect::<Vec<_>>(),
        [kg(21, 11), kg(20, 10)]
    );
    let mut bad = w.clone();
    bad.exercises[0].sets[0].values = kg(1, 0);
    assert!(s.edit_workout(bad).is_err());
    assert_eq!(s.workout(id).unwrap(), w);
    s.delete_workout(id).unwrap();
    assert!(s.workout(id).is_err());
}

#[test]
fn settings_have_defaults_and_are_kept() {
    let mut s = store();
    let d = s.settings().unwrap();
    assert_eq!(
        d,
        Settings {
            theme: Theme::System,
            pounds: false,
            miles: false,
            rest_s: 90,
            keep_awake: true,
            female_body: false,
            welcomed: false,
            pointed_out: false,
            no_alerts: false
        }
    );
    let new = Settings {
        pounds: true,
        rest_s: 120,
        ..d
    };
    s.save_settings(new.clone()).unwrap();
    assert_eq!(s.settings().unwrap(), new);
    s.start_workout(None, 1).unwrap();
    assert_eq!(
        s.add_exercises(vec!["press".into()]).unwrap().exercises[0].sets[0].rest_s,
        120
    );
}

#[test]
fn last_done_follows_the_routine_and_not_its_name() {
    let mut s = store();
    let id = upper(&mut s);
    assert!(s.last_done().unwrap().is_empty());
    for start in [1_000, 5_000] {
        s.start_workout(Some(id), start).unwrap();
        assert_eq!(s.last_done().unwrap().len(), usize::from(start > 1_000));
        finish_all(&mut s, start + 100);
    }
    let mut renamed = s.routines().unwrap().remove(0);
    renamed.name = "Monday".into();
    s.save_routine(renamed).unwrap();
    assert_eq!(s.last_done().unwrap(), [(id, 5_000)]);
}
