mod common;
use common::*;
use fit_core::*;

fn sets(w: &Workout, e: usize) -> Vec<Values> {
    w.exercises[e]
        .sets
        .iter()
        .map(|x| x.values.clone())
        .collect()
}

#[test]
fn target_wins_over_last_time_field_by_field() {
    let mut s = store();
    upper(&mut s);
    s.start_workout(Some(1), 1).unwrap();
    finish_all(&mut s, 100);
    let reps_only = Values {
        reps: Some(6),
        ..Default::default()
    };
    let id = s
        .save_routine(routine("B", vec![item("press", vec![plan(reps_only)])]))
        .unwrap();
    let w = s.start_workout(Some(id), 200).unwrap();
    assert_eq!(sets(&w, 0), [kg(20, 6)]);
    assert_eq!(w.exercises[0].sets[0].previous, Some(kg(20, 10)));
}

#[test]
fn rep_range_starts_at_its_lower_number() {
    let mut s = store();
    let set = PlannedSet {
        reps_max: Some(12),
        ..plan(kg(20, 8))
    };
    let id = s
        .save_routine(routine("A", vec![item("press", vec![set])]))
        .unwrap();
    assert_eq!(sets(&s.start_workout(Some(id), 1).unwrap(), 0), [kg(20, 8)]);
}

#[test]
fn no_target_and_no_history_is_blank() {
    let mut s = store();
    s.start_workout(None, 1).unwrap();
    let w = s.add_exercises(vec!["press".into()]).unwrap();
    assert_eq!(sets(&w, 0), vec![Values::default(); 3]);
    assert_eq!(w.current_set, Some(w.exercises[0].sets[0].id));
}

#[test]
fn last_time_is_the_latest_finished_workout_from_any_routine() {
    let mut s = store();
    for (kilos, end) in [(20, 100), (30, 300), (25, 200)] {
        s.start_workout(None, end - 50).unwrap();
        let w = s.add_exercises(vec!["press".into()]).unwrap();
        s.set_values(w.exercises[0].sets[0].id, kg(kilos, 5))
            .unwrap();
        s.complete_set(w.exercises[0].sets[0].id, end - 1).unwrap();
        s.finish_workout("x".into(), "".into(), end, false).unwrap();
    }
    s.start_workout(None, 400).unwrap();
    let w = s.add_exercises(vec!["press".into()]).unwrap();
    assert_eq!(w.exercises[0].sets[0].previous, Some(kg(30, 5)));
    assert_eq!(w.exercises[0].sets[1].previous, None);
}

#[test]
fn completing_twice_counts_once() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let first = w.exercises[0].sets[0].id;
    let a = s.complete_set(first, 1_000_000).unwrap();
    let b = s.complete_set(first, 1_005_000).unwrap();
    assert_eq!(a, b);
    assert_eq!(b.rest.unwrap().ends_at_ms, 1_090_000);
}

#[test]
fn completing_needs_reps_or_time_and_changes_nothing_on_error() {
    let mut s = store();
    s.start_workout(None, 1).unwrap();
    let w = s
        .add_exercises(vec!["press".into(), "plank".into()])
        .unwrap();
    assert!(s.complete_set(w.exercises[0].sets[0].id, 5).is_err());
    assert!(s.complete_set(w.exercises[1].sets[0].id, 5).is_err());
    assert_eq!(s.active_workout().unwrap().unwrap(), w);
    s.set_values(
        w.exercises[1].sets[0].id,
        Values {
            duration_s: Some(45),
            ..Default::default()
        },
    )
    .unwrap();
    assert!(s.complete_set(w.exercises[1].sets[0].id, 5).is_ok());
}

#[test]
fn negative_values_are_refused() {
    let mut s = store();
    s.start_workout(None, 1).unwrap();
    let w = s.add_exercises(vec!["press".into()]).unwrap();
    let id = w.exercises[0].sets[0].id;
    assert!(s.set_values(id, kg(-1, 5)).is_err());
    assert!(s.set_values(id, kg(1, -5)).is_err());
}

#[test]
fn a_finished_set_cannot_be_blanked() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let id = w.exercises[0].sets[0].id;
    s.complete_set(id, 2).unwrap();
    assert!(s.set_values(id, Values::default()).is_err());
    assert!(s.set_values(id, kg(22, 9)).is_ok());
}

#[test]
fn next_set_is_searched_to_the_end_then_from_the_start() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let (press, row) = (&w.exercises[0].sets, &w.exercises[1].sets);
    assert_eq!(
        s.complete_set(row[0].id, 2).unwrap().current_set,
        Some(row[1].id)
    );
    assert_eq!(
        s.complete_set(row[1].id, 3).unwrap().current_set,
        Some(press[0].id)
    );
}

#[test]
fn rest_can_be_off_changed_and_skipped() {
    let mut s = store();
    let no_rest = PlannedSet {
        rest_s: 0,
        ..plan(kg(20, 8))
    };
    let id = s
        .save_routine(routine(
            "A",
            vec![item(
                "press",
                vec![no_rest, plan(kg(20, 8)), plan(kg(20, 8)), plan(kg(20, 8))],
            )],
        ))
        .unwrap();
    let w = s.start_workout(Some(id), 1).unwrap();
    let ids: Vec<i64> = w.exercises[0].sets.iter().map(|x| x.id).collect();
    assert!(s.complete_set(ids[0], 1_000).unwrap().rest.is_none());
    s.complete_set(ids[1], 1_000_000).unwrap();
    let longer = s.change_rest(15, 1_000_000).unwrap().rest.unwrap();
    assert_eq!((longer.ends_at_ms, longer.full_s), (1_105_000, 105));
    assert!(s.change_rest(-9999, 1_010_000).unwrap().rest.is_none());
    s.complete_set(ids[2], 2_000_000).unwrap();
    assert!(s.skip_rest().unwrap().rest.is_none());
}

#[test]
fn undo_clears_the_rest_and_selects_the_set() {
    let mut s = store();
    let r = upper(&mut s);
    let before = s.start_workout(Some(r), 1).unwrap();
    let id = before.exercises[0].sets[0].id;
    s.complete_set(id, 1_000).unwrap();
    assert_eq!(s.undo_set(id).unwrap(), before);
}

#[test]
fn undoing_an_older_set_keeps_the_running_rest() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let ids: Vec<i64> = w.exercises[0].sets.iter().map(|x| x.id).collect();
    s.complete_set(ids[0], 1_000).unwrap();
    s.complete_set(ids[1], 2_000).unwrap();
    let after = s.undo_set(ids[0]).unwrap();
    assert_eq!(after.rest.unwrap().after_set, ids[1]);
}

#[test]
fn swap_before_any_set_replaces_in_place() {
    let mut s = store();
    s.start_workout(None, 1).unwrap();
    let w = s.add_exercises(vec!["machine".into()]).unwrap();
    s.set_values(w.exercises[0].sets[0].id, kg(50, 9)).unwrap();
    s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    s.finish_workout("x".into(), "".into(), 3, false).unwrap();

    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 10).unwrap();
    let w = s
        .swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    assert_eq!(w.exercises.len(), 2);
    assert_eq!(w.exercises[0].exercise.id, "machine");
    // Own last time where there is one; otherwise the planned reps with the weight of the last
    // working set of that time, never the weight planned for the other exercise.
    assert_eq!(sets(&w, 0), [kg(50, 9), kg(50, 10), kg(50, 8)]);
    assert_eq!(w.current_set, Some(w.exercises[0].sets[0].id));
}

#[test]
fn swap_after_one_set_keeps_that_set_with_the_original() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    let w = s
        .swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    let shape: Vec<_> = w
        .exercises
        .iter()
        .map(|e| (e.exercise.id.as_str(), e.sets.len()))
        .collect();
    assert_eq!(shape, [("press", 1), ("machine", 2), ("row", 2)]);
    assert_eq!(w.current_set, Some(w.exercises[1].sets[0].id));
}

#[test]
fn only_one_active_workout() {
    let mut s = store();
    s.start_workout(None, 1).unwrap();
    assert!(s.start_workout(None, 2).is_err());
}

#[test]
fn reopening_mid_rest_gives_the_same_workout() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("a.db");
    let path = path.to_str().unwrap();
    let mut s = Store::open(path).unwrap();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let before = s.complete_set(w.exercises[0].sets[0].id, 5_000).unwrap();
    assert!(before.rest.is_some());
    drop(s);
    assert_eq!(
        Store::open(path)
            .unwrap()
            .active_workout()
            .unwrap()
            .unwrap(),
        before
    );
}

#[test]
fn added_set_copies_the_row_above() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let w = s.add_set(w.exercises[0].id).unwrap();
    let new = &w.exercises[0].sets[3];
    assert_eq!(
        (new.values.clone(), new.rest_s, new.done_at_ms),
        (kg(20, 8), 90, None)
    );
}

#[test]
fn removing_and_moving() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let w = s.remove_set(w.exercises[0].sets[0].id).unwrap();
    assert_eq!(w.exercises[0].sets.len(), 2);
    assert_eq!(w.current_set, Some(w.exercises[0].sets[0].id));
    let w = s.move_exercise(w.exercises[1].id, 0).unwrap();
    assert_eq!(w.exercises[0].exercise.id, "row");
    let w = s.remove_exercise(w.exercises[0].id).unwrap();
    assert_eq!(w.exercises.len(), 1);
    let w = s
        .replace_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    assert_eq!(w.exercises[0].exercise.id, "machine");
}

#[test]
fn sets_of_a_finished_workout_are_not_live() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    finish_all(&mut s, 100);
    assert!(s.undo_set(w.exercises[0].sets[0].id).is_err());
    assert!(s.add_set(w.exercises[0].id).is_err());
}

#[test]
fn swapping_back_restores_the_plan() {
    let mut s = store();
    let r = upper(&mut s);
    let before = s.start_workout(Some(r), 1).unwrap();
    let id = before.exercises[0].id;
    s.swap_exercise(id, "machine".into()).unwrap();
    assert_eq!(s.swap_exercise(id, "press".into()).unwrap(), before);
}

#[test]
fn swapping_back_after_a_set_joins_the_rows_again() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let done = s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    let w = s
        .swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    let w = s.swap_exercise(w.exercises[1].id, "press".into()).unwrap();
    assert_eq!(w, done);
}

#[test]
fn swap_with_every_set_done_is_refused() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    for set in &w.exercises[1].sets {
        s.complete_set(set.id, 2).unwrap();
    }
    assert!(s
        .swap_exercise(w.exercises[1].id, "machine".into())
        .is_err());
    assert_eq!(s.active_workout().unwrap().unwrap().exercises.len(), 2);
}

#[test]
fn choosing_another_set_selects_it_and_ends_the_rest() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let w = s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    assert!(w.rest.is_some());
    let other = w.exercises[1].sets[1].id;
    let w = s.select_set(other).unwrap();
    assert_eq!((w.current_set, w.rest), (Some(other), None));
    assert!(s.select_set(9999).is_err());
    assert_eq!(s.active_workout().unwrap().unwrap(), w);
}

#[test]
fn adding_a_set_to_an_emptied_exercise_uses_last_time() {
    let mut s = store();
    let r = upper(&mut s);
    s.start_workout(Some(r), 1).unwrap();
    finish_all(&mut s, 100);
    s.start_workout(None, 200).unwrap();
    let mut w = s.add_exercises(vec!["press".into()]).unwrap();
    for set in w.exercises[0].sets.clone() {
        w = s.remove_set(set.id).unwrap();
    }
    assert_eq!(w.current_set, None);
    let w = s.add_set(w.exercises[0].id).unwrap();
    assert_eq!(sets(&w, 0), [kg(20, 10)]);
    assert_eq!(w.exercises[0].sets[0].rest_s, 90);
    assert_eq!(w.current_set, Some(w.exercises[0].sets[0].id));
}

#[test]
fn removing_the_set_you_rest_after_ends_the_rest() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let first = w.exercises[0].sets[0].id;
    let w = s.complete_set(first, 2).unwrap();
    assert!(w.rest.is_some());
    assert_eq!(s.remove_set(first).unwrap().rest, None);
}

#[test]
fn the_first_weight_is_carried_to_later_sets_that_have_none() {
    let mut s = store();
    let blank = |set_type| PlannedSet {
        set_type,
        ..plan(Values {
            reps: Some(10),
            ..Default::default()
        })
    };
    let sets = vec![
        blank(SetType::WarmUp),
        blank(SetType::Normal),
        blank(SetType::Normal),
        plan(kg(50, 5)),
    ];
    let id = s
        .save_routine(routine(
            "New",
            vec![
                item("press", sets),
                item("row", vec![blank(SetType::Normal)]),
            ],
        ))
        .unwrap();
    let w = s.start_workout(Some(id), 1).unwrap();
    let ids: Vec<i64> = w.exercises[0].sets.iter().map(|s| s.id).collect();
    let weights = |w: &Workout| -> Vec<Option<i64>> {
        w.exercises
            .iter()
            .flat_map(|e| &e.sets)
            .map(|s| s.values.weight_grams)
            .collect()
    };
    // A warm-up is lighter, so it says nothing about the sets after it.
    s.set_values(ids[0], kg(10, 10)).unwrap();
    let w = s.complete_set(ids[0], 2).unwrap();
    assert_eq!(weights(&w), [Some(10_000), None, None, Some(50_000), None]);
    s.set_values(ids[1], kg(30, 10)).unwrap();
    let w = s.complete_set(ids[1], 3).unwrap();
    assert_eq!(
        weights(&w),
        [Some(10_000), Some(30_000), Some(30_000), Some(50_000), None]
    );
}

#[test]
fn running_rows_say_what_was_planned_and_which_belong_together() {
    let mut s = store();
    let id = upper(&mut s);
    let w = s.start_workout(Some(id), 1).unwrap();
    let rows = |s: &Store| -> Vec<(String, i64)> {
        let rows = s.running_rows().unwrap();
        rows.into_iter().map(|r| (r.planned, r.slot)).collect()
    };
    assert_eq!(rows(&s), [("press".into(), 0), ("row".into(), 1)]);
    // A swap part-way splits a row in two, which still stand for one.
    s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    s.swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    let press = ("press".to_string(), 0);
    assert_eq!(rows(&s), [press.clone(), press, ("row".into(), 1)]);
    let now = s.running_rows().unwrap();
    let shown = s.active_workout().unwrap().unwrap();
    let ids: Vec<i64> = shown.exercises.iter().map(|e| e.id).collect();
    assert_eq!(now.iter().map(|r| r.id).collect::<Vec<_>>(), ids);
}

#[test]
fn running_rows_keep_the_planned_reps_however_many_were_done() {
    let mut s = store();
    let mut range = plan(kg(20, 8));
    range.reps_max = Some(12);
    let id = s
        .save_routine(routine(
            "Push",
            vec![item("press", vec![range.clone(), range.clone()])],
        ))
        .unwrap();
    let w = s.start_workout(Some(id), 1).unwrap();
    let set = w.exercises[0].sets[0].id;
    s.set_values(set, kg(20, 3)).unwrap();
    s.complete_set(set, 2).unwrap();
    s.add_set(w.exercises[0].id).unwrap();
    let planned = &s.running_rows().unwrap()[0].sets;
    // The added one was never planned.
    assert_eq!(planned, &[Some(range.clone()), Some(range), None]);
}

#[test]
fn a_routine_can_be_done_without_being_saved() {
    let mut s = store();
    let shown = routine("Push", vec![item("press", vec![plan(kg(20, 8))])]);
    assert_eq!(s.saved_routine(&shown).unwrap(), None);
    let w = s.start_unsaved(shown.clone(), 1).unwrap();
    assert_eq!(w.name, "Push");
    assert_eq!(w.exercises[0].sets[0].values, kg(20, 8));
    assert_eq!(s.running_rows().unwrap()[0].sets, [Some(plan(kg(20, 8)))]);
    s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    s.add_set(w.exercises[0].id).unwrap();
    // There is no routine of one's own to bring up to date.
    assert!(!s.finish_check().unwrap().routine_changed);
    s.finish_workout("Push".into(), String::new(), 3, true)
        .unwrap();
    assert!(s.routines().unwrap().is_empty());
    // Kept afterwards, it is found again.
    let id = s.keep_routine(shown.clone()).unwrap();
    assert_eq!(s.saved_routine(&shown).unwrap(), Some(id));
}
