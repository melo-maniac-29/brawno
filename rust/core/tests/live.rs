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
    // Over since a minute: more rest counts from now, and is all there is to fill.
    let over = s.change_rest(30, 2_150_000).unwrap().rest.unwrap();
    assert_eq!((over.ends_at_ms, over.full_s), (2_180_000, 30));
    // Part gone by: the whole gets longer by what was added.
    let more = s.change_rest(30, 2_170_000).unwrap().rest.unwrap();
    assert_eq!((more.ends_at_ms, more.full_s), (2_210_000, 60));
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
fn choosing_another_set_selects_it_and_keeps_the_rest() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let w = s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    assert!(w.rest.is_some());
    let other = w.exercises[1].sets[1].id;
    let w = s.select_set(other).unwrap();
    assert_eq!(
        (w.current_set, w.rest.unwrap().ends_at_ms),
        (Some(other), 90_002)
    );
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

/// Press and row with three sets each, started.
fn turns(s: &mut Store) -> (Workout, Vec<i64>, Vec<i64>) {
    let id = s
        .save_routine(routine(
            "A",
            vec![
                item(
                    "press",
                    vec![plan(kg(20, 10)), plan(kg(20, 10)), plan(kg(20, 10))],
                ),
                item(
                    "row",
                    vec![plan(kg(40, 10)), plan(kg(40, 10)), plan(kg(40, 10))],
                ),
            ],
        ))
        .unwrap();
    let w = s.start_workout(Some(id), 1).unwrap();
    let ids = |e: usize| w.exercises[e].sets.iter().map(|x| x.id).collect();
    let (press, row) = (ids(0), ids(1));
    (w, press, row)
}

fn after(s: &mut Store, set: i64, now: i64) -> Option<i64> {
    s.complete_set(set, now).unwrap().current_set
}

#[test]
fn two_exercises_in_turn_are_offered_one_after_the_other() {
    let mut s = store();
    let (_, press, row) = turns(&mut s);
    assert_eq!(after(&mut s, press[0], 10), Some(press[1]));
    // Gone over to the row: from now on the other one comes after each set, at its right set.
    s.select_set(row[0]).unwrap();
    assert_eq!(after(&mut s, row[0], 20), Some(press[1]));
    assert_eq!(after(&mut s, press[1], 30), Some(row[1]));
    assert_eq!(after(&mut s, row[1], 40), Some(press[2]));
    // Press is done: the row to its end.
    assert_eq!(after(&mut s, press[2], 50), Some(row[2]));
}

#[test]
fn two_sets_in_a_row_stay_with_that_exercise() {
    let mut s = store();
    let (_, press, row) = turns(&mut s);
    after(&mut s, press[0], 10);
    s.select_set(row[0]).unwrap();
    assert_eq!(after(&mut s, row[0], 20), Some(press[1]));
    // "or": back to the row, and another of it.
    s.select_set(row[1]).unwrap();
    assert_eq!(after(&mut s, row[1], 30), Some(row[2]));
}

#[test]
fn a_drop_set_is_not_pulled_from_its_set_by_taking_turns() {
    let mut s = store();
    let drop = PlannedSet {
        set_type: SetType::Drop,
        ..plan(kg(10, 10))
    };
    let three = |last| vec![plan(kg(20, 10)), plan(kg(20, 10)), last];
    // One that is left for later comes first: what follows in order is not the other of the two.
    let id = s
        .save_routine(routine(
            "A",
            vec![
                item("squat", vec![plan(kg(20, 10))]),
                item("press", three(plan(kg(20, 10)))),
                item("row", three(drop)),
            ],
        ))
        .unwrap();
    let w = s.start_workout(Some(id), 1).unwrap();
    let ids = |e: usize| -> Vec<i64> { w.exercises[e].sets.iter().map(|x| x.id).collect() };
    let (press, row) = (ids(1), ids(2));
    s.select_set(row[0]).unwrap();
    assert_eq!(after(&mut s, row[0], 10), Some(row[1]));
    s.select_set(press[0]).unwrap();
    assert_eq!(after(&mut s, press[0], 20), Some(row[1]));
    // The drop set follows its set at once, and the press has its turn after it.
    assert_eq!(after(&mut s, row[1], 30), Some(row[2]));
    assert_eq!(after(&mut s, row[2], 40), Some(press[1]));
}

#[test]
fn turns_are_taken_when_the_clock_was_put_back() {
    let mut s = store();
    let (_, press, row) = turns(&mut s);
    after(&mut s, press[0], 5_000_000);
    s.select_set(row[0]).unwrap();
    // An hour earlier by the clock, yet done after.
    assert_eq!(after(&mut s, row[0], 1_400_000), Some(press[1]));
    assert_eq!(after(&mut s, press[1], 1_500_000), Some(row[1]));
    assert_eq!(after(&mut s, row[1], 1_600_000), Some(press[2]));
}

#[test]
fn a_rest_is_never_longer_than_it_was_set() {
    let mut s = store();
    let (_, press, _) = turns(&mut s);
    s.complete_set(press[0], 5_000_000).unwrap();
    // The clock was put back an hour: what is left counts from now.
    let now = 1_400_000;
    let rest = s.change_rest(0, now).unwrap().rest.unwrap();
    assert_eq!((rest.ends_at_ms, rest.full_s), (now + 90_000, 90));
    let more = s.change_rest(30, now - 3_600_000).unwrap().rest.unwrap();
    assert_eq!(
        (more.ends_at_ms, more.full_s),
        (now - 3_600_000 + 120_000, 120)
    );
}

#[test]
fn turns_are_not_taken_across_the_parts_or_with_a_skipped_exercise() {
    let mut s = store();
    let w = in_parts(&mut s);
    let (warm, press) = (w.exercises[0].sets[0].id, &w.exercises[1].sets);
    s.select_set(press[0].id).unwrap();
    s.complete_set(press[0].id, 10).unwrap();
    s.select_set(warm).unwrap();
    assert_eq!(after(&mut s, warm, 20), Some(press[1].id));
    assert_eq!(after(&mut s, press[1].id, 30), Some(press[2].id));

    let mut s = store();
    let (w, press, row) = turns(&mut s);
    after(&mut s, press[0], 10);
    s.skip_exercise(w.exercises[0].id, true).unwrap();
    assert_eq!(after(&mut s, row[0], 20), Some(row[1]));
}

#[test]
fn turns_are_taken_after_the_app_was_closed() {
    let path = std::env::temp_dir().join(format!("turns-{}.db", std::process::id()));
    let _ = std::fs::remove_file(&path);
    let mut s = Store::open(path.to_str().unwrap()).unwrap();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    let (_, press, row) = turns(&mut s);
    after(&mut s, press[0], 10);
    s.select_set(row[0]).unwrap();
    after(&mut s, row[0], 20);
    drop(s);
    let mut s = Store::open(path.to_str().unwrap()).unwrap();
    assert_eq!(after(&mut s, press[1], 30), Some(row[1]));
    std::fs::remove_file(path).unwrap();
}

#[test]
fn leaving_a_done_set_goes_back_to_where_one_was_and_the_rest_goes_on() {
    let mut s = store();
    let (_, press, row) = turns(&mut s);
    s.select_set(row[0]).unwrap();
    s.complete_set(row[0], 10).unwrap();
    let rest = s.select_set(row[1]).unwrap().rest;
    s.select_set(row[0]).unwrap();
    let w = s.leave_done_set(Some(row[1])).unwrap();
    assert_eq!((w.current_set, w.rest), (Some(row[1]), rest));
    // With no such set any more, the first still to do.
    s.select_set(row[0]).unwrap();
    let w = s.leave_done_set(Some(row[0])).unwrap();
    assert_eq!((w.current_set, w.rest), (Some(press[0]), rest));
}

/// A warm-up, three sets of press, one of row and a stretch.
fn in_parts(s: &mut Store) -> Workout {
    let part = |section, id: &str, sets| RoutineExercise {
        section,
        ..item(id, sets)
    };
    let held = plan(Values {
        duration_s: Some(30),
        ..Default::default()
    });
    let id = s
        .save_routine(routine(
            "A",
            vec![
                part(Section::WarmUp, "squat", vec![plan(kg(10, 10))]),
                item(
                    "press",
                    vec![plan(kg(20, 10)), plan(kg(20, 10)), plan(kg(20, 10))],
                ),
                item("row", vec![plan(kg(40, 10))]),
                part(Section::Stretch, "plank", vec![held]),
            ],
        ))
        .unwrap();
    s.start_workout(Some(id), 1).unwrap()
}

#[test]
fn one_exercise_is_skipped_and_brought_back() {
    let mut s = store();
    let (w, press, row) = turns(&mut s);
    s.complete_set(press[0], 1_000).unwrap();
    let (first, second) = (w.exercises[0].id, w.exercises[1].id);
    let skipped = s.skip_exercise(first, true).unwrap();
    assert!(skipped.exercises[0].skipped);
    assert_eq!((skipped.current_set, skipped.rest), (Some(row[0]), None));
    assert_eq!(skipped.exercises[0].sets.len(), 3, "nothing is removed");
    let back = s.skip_exercise(first, false).unwrap();
    assert!(!back.exercises[0].skipped);
    assert_eq!(back.current_set, Some(press[1]));
    // Doing a set of a skipped one brings it back.
    s.skip_exercise(second, true).unwrap();
    assert!(!s.complete_set(row[0], 2_000).unwrap().exercises[1].skipped);
    assert!(s.skip_exercise(9999, true).is_err());
}

fn of(grams: Option<i64>, reps: i64) -> Values {
    Values {
        weight_grams: grams,
        reps: Some(reps),
        ..Default::default()
    }
}

#[test]
fn a_lighter_day_takes_a_tenth_off_and_a_set_away() {
    let mut s = store();
    let typed = |set_type, grams| PlannedSet {
        set_type,
        ..plan(of(grams, 10))
    };
    let part = |section, id: &str, sets| RoutineExercise {
        section,
        ..item(id, sets)
    };
    let mut three = vec![typed(SetType::WarmUp, Some(30_000))];
    three.extend([0; 3].map(|_| typed(SetType::Normal, Some(60_000))));
    let id = s
        .save_routine(routine(
            "A",
            vec![
                part(Section::WarmUp, "squat", vec![plan(of(Some(20_000), 10))]),
                item("press", three),
                // Two sets stay two. Never under 2 kg where that much was planned, so 3 kg becomes 2.
                item(
                    "row",
                    vec![plan(of(Some(2_000), 10)), plan(of(Some(2_000), 10))],
                ),
                item("squat", vec![plan(of(Some(3_000), 10))]),
            ],
        ))
        .unwrap();
    assert_eq!(
        s.offered_weights(id, true).unwrap(),
        [Some(52_500), Some(2_000), Some(2_000)]
    );
    assert_eq!(
        s.offered_weights(id, false).unwrap(),
        [Some(60_000), Some(2_000), Some(3_000)]
    );
    assert_eq!(s.active_workout().unwrap(), None, "looking starts nothing");

    let w = s.start_lighter(id, 1).unwrap();
    assert_eq!(sets(&w, 0), [of(Some(20_000), 10)], "the warm-up stays");
    let press = of(Some(52_500), 10);
    assert_eq!(
        sets(&w, 1),
        [of(Some(30_000), 10), press.clone(), press.clone()]
    );
    assert_eq!(sets(&w, 2).len(), 2);
    // Only today: the plan is as it was, and nothing is offered to be written into it.
    finish_all_keeping(&mut s);
    assert_eq!(
        s.offered_weights(id, false).unwrap()[0],
        Some(60_000),
        "the plan's own numbers"
    );
    assert_eq!(s.routines().unwrap()[0].exercises[1].sets.len(), 4);
}

#[test]
fn a_set_dropped_on_a_lighter_day_is_not_counted_as_missed() {
    let mut s = store();
    let range = PlannedSet {
        reps_max: Some(10),
        ..plan(of(None, 8))
    };
    let mut day = routine("A", vec![item("press", vec![range.clone(); 3])]);
    day.id = s.save_routine(day.clone()).unwrap();
    let w = s.start_workout(Some(day.id), 1).unwrap();
    for set in &w.exercises[0].sets {
        s.set_values(set.id, kg(60, 8)).unwrap();
    }
    finish_all_keeping(&mut s);
    let w = s.start_lighter(day.id, 10).unwrap();
    for set in &w.exercises[0].sets {
        s.set_values(set.id, kg(50, 10)).unwrap();
    }
    finish_all_keeping(&mut s);
    // Since then the routine has two sets, and both were done to the top.
    day.exercises[0].sets.pop();
    s.save_routine(day.clone()).unwrap();
    let w = s.start_workout(Some(day.id), 20).unwrap();
    assert!(w.exercises[0].step_up.is_some());
}

fn finish_all_keeping(s: &mut Store) {
    let w = s.active_workout().unwrap().unwrap();
    for set in w.exercises.iter().flat_map(|e| &e.sets) {
        s.complete_set(set.id, 2).unwrap();
    }
    assert!(!s.finish_check().unwrap().routine_changed);
    s.finish_workout(w.name, String::new(), 3, true).unwrap();
}

#[test]
fn a_lighter_day_leaves_help_and_body_weight_and_counts_pounds_in_five() {
    let mut s = store();
    s.sync_catalog(
        CATALOG,
        r#"{"plank":"Duration","dip":"BodyweightAssisted","row":"BodyweightReps"}"#,
        COMMON,
    )
    .unwrap();
    let mut settings = s.settings().unwrap();
    settings.pounds = true;
    s.save_settings(settings).unwrap();
    // 100 lb.
    let id = s
        .save_routine(routine(
            "A",
            vec![
                item("press", vec![plan(of(Some(45_359), 8))]),
                item("dip", [0; 3].map(|_| plan(of(Some(45_359), 8))).to_vec()),
                item("row", [0; 3].map(|_| plan(of(None, 8))).to_vec()),
            ],
        ))
        .unwrap();
    // 90 lb, and the help as it was.
    assert_eq!(
        s.offered_weights(id, true).unwrap(),
        [Some(40_823), Some(45_359), None]
    );
    let w = s.start_lighter(id, 1).unwrap();
    assert_eq!((sets(&w, 1).len(), sets(&w, 2).len()), (2, 2));
}

/// A press, then a plank held for 30 seconds twice.
fn holding() -> (Store, Workout) {
    let mut s = store();
    s.sync_catalog(CATALOG, r#"{"plank":"Duration"}"#, COMMON)
        .unwrap();
    let held = PlannedSet {
        target: Values {
            duration_s: Some(30),
            ..Default::default()
        },
        ..plan(kg(1, 1))
    };
    let id = s
        .save_routine(routine(
            "A",
            vec![
                item("press", vec![plan(kg(20, 10))]),
                item("plank", vec![held.clone(), held]),
            ],
        ))
        .unwrap();
    let w = s.start_workout(Some(id), 1).unwrap();
    (s, w)
}

#[test]
fn a_time_being_held_is_kept_with_the_workout() {
    let (mut s, w) = holding();
    let (press, plank) = (w.exercises[0].sets[0].id, w.exercises[1].sets[0].id);
    s.complete_set(press, 1_000).unwrap();
    let w = s.start_hold(plank, false, 2_000).unwrap();
    let held = Hold {
        set_id: plank,
        ends_at_ms: 32_000,
        full_s: 30,
        second_side: false,
    };
    assert_eq!(w.hold, Some(held));
    assert_eq!(
        (w.current_set, w.rest),
        (Some(plank), None),
        "the rest is over"
    );
    // Also after the app was closed, long after the end.
    assert_eq!(s.active_workout().unwrap().unwrap().hold, Some(held));
    let w = s.start_hold(plank, true, 40_000).unwrap();
    assert!(w.hold.unwrap().second_side);
    assert_eq!(s.stop_hold().unwrap().hold, None);
    assert!(s.start_hold(press, false, 1).is_err(), "nothing to hold");
}

#[test]
fn a_hold_goes_with_its_set() {
    let (mut s, w) = holding();
    let (press, plank) = (w.exercises[0].sets[0].id, w.exercises[1].sets[0].id);
    let row = w.exercises[1].id;
    let start = |s: &mut Store| s.start_hold(plank, false, 2_000).unwrap().hold.is_some();
    assert!(start(&mut s));
    assert_eq!(s.select_set(press).unwrap().hold, None, "gone elsewhere");
    assert!(start(&mut s));
    assert_eq!(s.skip_exercise(row, true).unwrap().hold, None, "skipped");
    s.skip_exercise(row, false).unwrap();
    assert!(start(&mut s));
    assert_eq!(s.complete_set(plank, 3_000).unwrap().hold, None, "done");
    assert!(s.start_hold(plank, false, 4_000).is_err(), "done already");
}

#[test]
fn a_note_can_be_written_on_an_exercise_while_training() {
    let (mut s, w) = holding();
    let w = s
        .set_note(w.exercises[0].id, "  Seat at 4 \n".into())
        .unwrap();
    assert_eq!(w.exercises[0].notes, "Seat at 4");
    finish_all(&mut s, 100);
    assert_eq!(s.workout(w.id).unwrap().exercises[0].notes, "Seat at 4");
}

/// A finished workout of the plan `routine`, with `note` typed on its first exercise.
fn noted(s: &mut Store, routine: i64, note: Option<&str>, at_ms: i64) {
    let w = s.start_workout(Some(routine), at_ms).unwrap();
    if let Some(note) = note {
        s.set_note(w.exercises[0].id, note.into()).unwrap();
    }
    s.complete_set(w.exercises[0].sets[0].id, at_ms).unwrap();
    s.finish_workout("Day".into(), String::new(), at_ms + 1, false)
        .unwrap();
}

fn last_note(s: &mut Store, routine: i64) -> Option<String> {
    let w = s.start_workout(Some(routine), 9_000_000).unwrap();
    let note = w.exercises[0].last_note.clone();
    s.discard_workout().unwrap();
    note
}

#[test]
fn the_note_of_the_last_time_comes_along() {
    let mut s = store();
    let day = upper(&mut s);
    assert_eq!(last_note(&mut s, day), None);
    noted(&mut s, day, Some("Seat on 4"), 1000);
    assert_eq!(last_note(&mut s, day).as_deref(), Some("Seat on 4"));
    // It stays until another is written.
    noted(&mut s, day, None, 2000);
    assert_eq!(last_note(&mut s, day).as_deref(), Some("Seat on 4"));
    noted(&mut s, day, Some("Seat on 5"), 3000);
    assert_eq!(last_note(&mut s, day).as_deref(), Some("Seat on 5"));
}

#[test]
fn a_note_from_the_warm_up_comes_along_too() {
    let mut s = store();
    let day = upper(&mut s);
    let mut warm = item("press", vec![plan(kg(10, 10))]);
    warm.section = Section::WarmUp;
    let warm = s.save_routine(routine("Warm", vec![warm])).unwrap();
    noted(&mut s, warm, Some("Seat on 4"), 1000);
    assert_eq!(last_note(&mut s, day).as_deref(), Some("Seat on 4"));
}

#[test]
fn a_cleared_note_does_not_come_back() {
    let mut s = store();
    let day = upper(&mut s);
    noted(&mut s, day, Some("Seat on 4"), 1000);
    let w = s.start_workout(Some(day), 2000).unwrap();
    let id = w.exercises[0].id;
    s.set_note(id, "Seat on 5".into()).unwrap();
    let w = s.clear_note(id).unwrap();
    assert_eq!(w.exercises[0].notes, "");
    assert_eq!(w.exercises[0].last_note, None);
    s.discard_workout().unwrap();
    // Not later either, and saving the settings does not undo it.
    let mut settings = s.settings().unwrap();
    settings.rest_s += 1;
    s.save_settings(settings).unwrap();
    assert_eq!(last_note(&mut s, day), None);
    // One written afterwards comes along again, also one of the same workout.
    let w = s.start_workout(Some(day), 3000).unwrap();
    s.clear_note(w.exercises[0].id).unwrap();
    s.set_note(w.exercises[0].id, "Seat on 6".into()).unwrap();
    s.complete_set(w.exercises[0].sets[0].id, 3000).unwrap();
    s.finish_workout("Day".into(), String::new(), 3001, false)
        .unwrap();
    assert_eq!(last_note(&mut s, day).as_deref(), Some("Seat on 6"));
}

#[test]
fn a_plans_own_note_is_not_said_again_as_one_of_last_time() {
    let mut s = store();
    let mut coached = item("press", vec![plan(kg(20, 10))]);
    coached.notes = "Slow.".into();
    let coached = s.save_routine(routine("Coached", vec![coached])).unwrap();
    let day = upper(&mut s);
    noted(&mut s, coached, None, 1000);
    assert_eq!(last_note(&mut s, day), None);
    noted(&mut s, coached, Some("Bench on 2"), 2000);
    assert_eq!(last_note(&mut s, coached).as_deref(), Some("Bench on 2"));
    assert_eq!(last_note(&mut s, day).as_deref(), Some("Bench on 2"));
}

#[test]
fn a_note_written_today_takes_the_place_of_the_last_one() {
    let mut s = store();
    let day = upper(&mut s);
    noted(&mut s, day, Some("Seat on 4"), 1000);
    let w = s.start_workout(Some(day), 2000).unwrap();
    let w = s.set_note(w.exercises[0].id, "Seat on 5".into()).unwrap();
    assert_eq!(w.exercises[0].last_note, None);
}

#[test]
fn a_note_stays_with_its_exercise_when_swapping() {
    let mut s = store();
    let mut press = item("press", vec![plan(kg(20, 10)); 3]);
    press.notes = "safety bar".into();
    let r = s.save_routine(routine("A", vec![press])).unwrap();
    let w = s.start_workout(Some(r), 1).unwrap();
    let id = w.exercises[0].id;
    s.set_note(id, "left wrist hurts".into()).unwrap();
    let w = s.swap_exercise(id, "machine".into()).unwrap();
    assert_eq!(w.exercises[0].notes, "");
    s.set_note(id, "pin 7".into()).unwrap();
    let w = s.swap_exercise(id, "press".into()).unwrap();
    assert_eq!(w.exercises[0].notes, "safety bar");

    // After a set, what was done keeps its note and the rest goes without it.
    s.complete_set(w.exercises[0].sets[0].id, 2).unwrap();
    s.set_note(id, "left wrist hurts".into()).unwrap();
    let w = s.swap_exercise(id, "machine".into()).unwrap();
    let notes: Vec<&str> = w.exercises.iter().map(|e| e.notes.as_str()).collect();
    assert_eq!(notes, ["left wrist hurts", ""]);
}

#[test]
fn a_set_added_to_a_stand_in_has_reps_after_swapping_back() {
    let mut s = store();
    let r = upper(&mut s);
    let w = s.start_workout(Some(r), 1).unwrap();
    let id = w.exercises[0].id;
    s.swap_exercise(id, "machine".into()).unwrap();
    s.add_set(id).unwrap();
    let w = s.swap_exercise(id, "press".into()).unwrap();
    assert_eq!(sets(&w, 0)[3].reps, Some(8));
    assert_eq!(sets(&w, 0)[3].weight_grams, None);

    finish_all_but_keep(&mut s);
    let routine = s.routines().unwrap().remove(0);
    let added = &routine.exercises[0].sets[3];
    assert_eq!(added.target.reps, Some(8));
}

/// Does the three planned sets and finishes, changing the routine to what today was.
fn finish_all_but_keep(s: &mut Store) {
    let w = s.active_workout().unwrap().unwrap();
    for set in &w.exercises[0].sets[..3] {
        s.complete_set(set.id, 5).unwrap();
    }
    s.finish_workout("Upper".into(), String::new(), 10, true)
        .unwrap();
}
