//! The numbers a new set is offered.
mod common;

use common::*;
use fit_core::*;

fn values(w: &Workout, e: usize) -> Vec<Values> {
    w.exercises[e]
        .sets
        .iter()
        .map(|x| x.values.clone())
        .collect()
}

fn grams(grams: i64, reps: i64) -> Values {
    Values {
        weight_grams: Some(grams),
        reps: Some(reps),
        ..Default::default()
    }
}

fn reps(reps: i64) -> Values {
    Values {
        reps: Some(reps),
        ..Default::default()
    }
}

/// A set of `low` to `top` reps, the weight left open.
fn range(low: i64, top: i64) -> PlannedSet {
    PlannedSet {
        reps_max: Some(top),
        ..plan(reps(low))
    }
}

fn of_type(set_type: SetType, set: PlannedSet) -> PlannedSet {
    PlannedSet { set_type, ..set }
}

/// A routine of one exercise.
fn saved(s: &mut Store, id: &str, sets: Vec<PlannedSet>) -> i64 {
    s.save_routine(routine("A", vec![item(id, sets)])).unwrap()
}

/// Does the routine once with these numbers, one for each set; None leaves a set undone.
fn train(s: &mut Store, routine: i64, done: &[Option<Values>], at: i64) {
    let w = s.start_workout(Some(routine), at).unwrap();
    let sets: Vec<i64> = w
        .exercises
        .iter()
        .flat_map(|e| e.sets.iter().map(|x| x.id))
        .collect();
    for (id, value) in sets.into_iter().zip(done) {
        if let Some(value) = value {
            s.set_values(id, value.clone()).unwrap();
            s.complete_set(id, at + 1).unwrap();
        }
    }
    s.finish_workout("x".into(), "".into(), at + 2, false)
        .unwrap();
}

/// Three sets of 6 to 10, done once with these numbers, and started again.
fn after(id: &str, done: &[Option<Values>]) -> (Store, Workout) {
    let mut s = store();
    let r = saved(&mut s, id, vec![range(6, 10); 3]);
    train(&mut s, r, done, 100);
    let w = s.start_workout(Some(r), 200).unwrap();
    (s, w)
}

#[test]
fn a_range_of_reps_offers_what_was_done_last_time() {
    let (_, w) = after(
        "press",
        &[
            Some(kg(65, 8)),
            Some(kg(65, 7)),
            Some(kg(60, 4)), // below the range
        ],
    );
    assert_eq!(values(&w, 0), [kg(65, 8), kg(65, 7), kg(60, 6)]);
    assert_eq!(w.exercises[0].step_up, None);
}

#[test]
fn a_set_not_done_last_time_takes_the_last_one_done() {
    let (_, w) = after("press", &[Some(kg(65, 8)), Some(kg(60, 7)), None]);
    assert_eq!(values(&w, 0), [kg(65, 8), kg(60, 7), kg(60, 7)]);
}

#[test]
fn every_set_at_the_top_offers_the_next_step_and_says_why() {
    let (mut s, w) = after(
        "press",
        &[Some(kg(65, 10)), Some(kg(65, 11)), Some(kg(65, 10))],
    );
    assert_eq!(values(&w, 0), vec![grams(67_500, 6); 3]);
    let why = StepUp {
        last_weight_grams: 65_000,
        last_reps: vec![10, 11, 10],
        step_grams: 2500,
    };
    assert_eq!(w.exercises[0].step_up, Some(why));
    // Another weight typed everywhere: the reason no longer speaks of what is offered.
    let mut w = w;
    for set in w.exercises[0].sets.clone() {
        w = s.set_values(set.id, kg(65, 6)).unwrap();
    }
    assert_eq!(w.exercises[0].step_up, None);
}

#[test]
fn no_step_unless_all_planned_sets_were_done_at_one_weight_and_topped_the_range() {
    for done in [
        [Some(kg(65, 10)), Some(kg(65, 10)), None],
        [Some(kg(65, 10)), Some(kg(65, 10)), Some(kg(60, 10))],
        [Some(kg(65, 10)), Some(kg(65, 10)), Some(kg(65, 9))],
    ] {
        let (_, w) = after("press", &done);
        assert_eq!(w.exercises[0].step_up, None, "{done:?}");
        assert_eq!(values(&w, 0)[0], kg(65, 10), "{done:?}");
    }
}

#[test]
fn a_set_left_undone_counts_even_when_fewer_are_planned_now() {
    let mut s = store();
    let four = saved(&mut s, "press", vec![range(6, 10); 4]);
    train(
        &mut s,
        four,
        &[Some(kg(65, 10)), Some(kg(65, 10)), Some(kg(65, 10)), None],
        100,
    );
    let three = saved(&mut s, "press", vec![range(6, 10); 3]);
    let w = s.start_workout(Some(three), 200).unwrap();
    assert_eq!(values(&w, 0), vec![kg(65, 10); 3]);
}

#[test]
fn a_fixed_target_stays() {
    let mut s = store();
    let weight = PlannedSet {
        reps_max: Some(10),
        ..plan(kg(20, 6))
    };
    let exact = plan(reps(8));
    let r = saved(&mut s, "press", vec![weight, exact]);
    train(&mut s, r, &[Some(kg(30, 10)), Some(kg(30, 12))], 100);
    let w = s.start_workout(Some(r), 200).unwrap();
    assert_eq!(values(&w, 0), [kg(20, 10), kg(30, 8)]);
    assert_eq!(w.exercises[0].step_up, None);
}

#[test]
fn the_step_is_smaller_for_light_weights_and_follows_the_unit() {
    let pound = |n: f64| (n * 453.59237).round() as i64;
    for (pounds, last, next) in [
        (false, 9000, 10_000),
        (false, 10_000, 12_500),
        // Nothing between half kilos can be loaded.
        (false, 22_200, 24_500),
        (true, pound(15.0), pound(17.5)),
        (true, pound(20.0), pound(25.0)),
        (true, pound(135.0), pound(140.0)),
        // A weight logged in kilograms, shown as 143.3 lb.
        (true, 65_000, pound(147.5)),
    ] {
        let mut s = store();
        s.save_settings(Settings {
            pounds,
            ..Default::default()
        })
        .unwrap();
        let r = saved(&mut s, "press", vec![range(6, 10)]);
        train(&mut s, r, &[Some(grams(last, 10))], 100);
        let w = s.start_workout(Some(r), 200).unwrap();
        assert_eq!(values(&w, 0), [grams(next, 6)], "{pounds} {last}");
    }
}

#[test]
fn help_goes_down_and_body_weight_alone_only_repeats() {
    let mut s = store();
    s.sync_catalog(
        CATALOG,
        r#"{"plank":"Duration","dip":"BodyweightAdded","machine":"BodyweightAssisted","squat":"BodyweightReps"}"#,
        COMMON,
    )
    .unwrap();
    for (id, done, offered) in [
        ("machine", kg(30, 10), grams(27_500, 6)),
        ("machine", kg(5, 10), grams(4000, 6)),
        ("machine", kg(0, 10), kg(0, 10)),
        ("dip", kg(0, 10), kg(0, 10)),
        ("dip", reps(10), reps(10)),
        ("dip", kg(10, 10), grams(12_500, 6)),
        ("squat", reps(10), reps(10)),
        ("press", kg(0, 10), kg(0, 10)),
    ] {
        let r = saved(&mut s, id, vec![range(6, 10)]);
        train(&mut s, r, std::slice::from_ref(&Some(done.clone())), 100);
        let w = s.start_workout(Some(r), 200).unwrap();
        assert_eq!(values(&w, 0), [offered], "{id} {done:?}");
        s.discard_workout().unwrap();
        // Each case starts without history.
        let old = s.workouts(None, 1).unwrap()[0].id;
        s.delete_workout(old).unwrap();
    }
}

#[test]
fn warm_up_and_drop_sets_keep_to_their_own_numbers() {
    let mut s = store();
    let sets = vec![
        of_type(SetType::WarmUp, range(6, 10)),
        range(6, 10),
        range(6, 10),
        of_type(SetType::Drop, range(6, 10)),
    ];
    let r = saved(&mut s, "press", sets);
    // The warm-up left out last time must not move the others along.
    train(
        &mut s,
        r,
        &[None, Some(kg(65, 10)), Some(kg(65, 10)), Some(kg(40, 10))],
        100,
    );
    let w = s.start_workout(Some(r), 200).unwrap();
    assert_eq!(
        values(&w, 0),
        [reps(6), grams(67_500, 6), grams(67_500, 6), kg(40, 10)]
    );
    let previous: Vec<_> = w.exercises[0]
        .sets
        .iter()
        .map(|x| x.previous.clone())
        .collect();
    assert_eq!(
        previous,
        [None, Some(kg(65, 10)), Some(kg(65, 10)), Some(kg(40, 10))]
    );
}

#[test]
fn a_warm_up_done_first_is_not_taken_for_a_working_set() {
    let mut s = store();
    let r = saved(
        &mut s,
        "press",
        vec![of_type(SetType::WarmUp, range(6, 10)), range(6, 10)],
    );
    train(&mut s, r, &[Some(kg(30, 10)), Some(kg(65, 8))], 100);
    assert_eq!(s.last_working_set("press").unwrap(), Some(kg(65, 8)));
    // Without warm-up sets in the plan.
    let plain = saved(&mut s, "press", vec![range(6, 10); 2]);
    let w = s.start_workout(Some(plain), 200).unwrap();
    assert_eq!(values(&w, 0), vec![kg(65, 8); 2]);
    s.discard_workout().unwrap();
    s.start_workout(None, 300).unwrap();
    let w = s.add_exercises(vec!["press".into()]).unwrap();
    assert_eq!(values(&w, 0), [kg(65, 8), kg(65, 8), kg(65, 8)]);
}

#[test]
fn last_working_set_passes_over_what_has_none() {
    let mut s = store();
    assert_eq!(s.last_working_set("press").unwrap(), None);
    let r = saved(&mut s, "press", vec![range(6, 10)]);
    train(&mut s, r, &[Some(kg(65, 8))], 100);
    let warm = saved(
        &mut s,
        "press",
        vec![of_type(SetType::WarmUp, range(6, 10))],
    );
    train(&mut s, warm, &[Some(kg(30, 10))], 200);
    let mut part = item("press", vec![range(6, 10)]);
    part.section = Section::WarmUp;
    let part = s.save_routine(routine("W", vec![part])).unwrap();
    train(&mut s, part, &[Some(kg(10, 10))], 300);
    assert_eq!(s.last_working_set("press").unwrap(), Some(kg(65, 8)));
}

#[test]
fn a_stand_in_and_the_way_back_follow_the_same_rules() {
    let mut s = store();
    let machine = saved(&mut s, "machine", vec![range(6, 10); 2]);
    train(&mut s, machine, &[Some(kg(50, 10)), Some(kg(50, 10))], 100);
    let r = saved(&mut s, "press", vec![range(6, 10); 2]);
    train(&mut s, r, &[Some(kg(20, 7)), Some(kg(20, 7))], 200);
    let w = s.start_workout(Some(r), 300).unwrap();
    let w = s
        .swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    assert_eq!(values(&w, 0), vec![grams(52_500, 6); 2]);
    assert!(w.exercises[0].step_up.is_some());
    let w = s.swap_exercise(w.exercises[0].id, "press".into()).unwrap();
    assert_eq!(values(&w, 0), vec![kg(20, 7); 2]);
    assert_eq!(w.exercises[0].step_up, None);
}

#[test]
fn an_unsaved_routine_such_as_a_teams_follows_the_same_rules() {
    let mut s = store();
    let r = saved(&mut s, "press", vec![range(6, 10)]);
    train(&mut s, r, &[Some(kg(65, 10))], 100);
    let team = routine("Team", vec![item("press", vec![range(6, 10)])]);
    let w = s.start_unsaved(team, 200).unwrap();
    assert_eq!(values(&w, 0), [grams(67_500, 6)]);
}

#[test]
fn a_workout_already_running_keeps_its_numbers_and_gets_no_reason() {
    let (mut s, w) = after("press", &vec![Some(kg(65, 10)); 3]);
    // As the version before had filled it in.
    let mut w = w;
    for set in w.exercises[0].sets.clone() {
        w = s.set_values(set.id, reps(6)).unwrap();
    }
    assert_eq!(s.active_workout().unwrap().unwrap(), w);
    assert_eq!(w.exercises[0].step_up, None);
}

#[test]
fn doing_it_again_takes_the_same_kind_of_set_from_last_time() {
    let mut s = store();
    let r = saved(
        &mut s,
        "press",
        vec![of_type(SetType::WarmUp, range(6, 10)), range(6, 10)],
    );
    train(&mut s, r, &[Some(kg(30, 10)), Some(kg(65, 8))], 100);
    let old = s.workouts(None, 1).unwrap()[0].id;
    let plain = saved(&mut s, "press", vec![range(6, 10)]);
    train(&mut s, plain, &[Some(kg(70, 7))], 200);
    let w = s.repeat_workout(old, 300).unwrap();
    assert_eq!(values(&w, 0), [kg(30, 10), kg(70, 7)]);
}

#[test]
fn a_weight_from_the_other_unit_is_offered_as_it_can_be_loaded() {
    let pound = |n: f64| (n * 453.59237).round() as i64;
    for (pounds, last, next) in [
        // 143.3 lb and 134.48 lb are on no bar.
        (true, 65_000, pound(142.5)),
        (true, 61_000, pound(135.0)),
        // 9.98 kg.
        (false, pound(22.0), 10_000),
        // Typed in this unit, or in neither: as it was.
        (true, pound(22.0), pound(22.0)),
        (false, 61_250, 61_250),
        (false, 22_200, 22_200),
    ] {
        let mut s = store();
        s.save_settings(Settings {
            pounds,
            ..Default::default()
        })
        .unwrap();
        let r = saved(&mut s, "press", vec![plan(reps(8))]);
        train(&mut s, r, &[Some(grams(last, 8))], 100);
        let w = s.start_workout(Some(r), 200).unwrap();
        assert_eq!(values(&w, 0), [grams(next, 8)], "{pounds} {last}");
        assert_eq!(w.exercises[0].sets[0].previous, Some(grams(last, 8)));
        s.discard_workout().unwrap();
        let old = s.workouts(None, 1).unwrap()[0].id;
        let again = s.repeat_workout(old, 300).unwrap();
        assert_eq!(values(&again, 0), [grams(next, 8)], "again {pounds} {last}");
    }
}

#[test]
fn a_lighter_day_starts_from_the_offer_and_never_asks_for_more() {
    let mut s = store();
    let r = saved(&mut s, "press", vec![range(6, 10); 3]);
    // Every set at the top, so more weight is due.
    train(&mut s, r, &[0; 3].map(|_| Some(kg(60, 10))), 100);
    assert_eq!(s.offered_weights(r, false).unwrap(), [Some(62_500)]);
    assert_eq!(s.offered_weights(r, true).unwrap(), [Some(52_500)]);
    let w = s.start_lighter(r, 200).unwrap();
    // The reps of last time, not the bottom of the range that more weight would bring.
    assert_eq!(values(&w, 0), [grams(52_500, 10), grams(52_500, 10)]);
    assert_eq!(w.exercises[0].step_up, None);
}

#[test]
fn what_is_swapped_in_or_added_on_a_lighter_day_is_lighter_too() {
    let mut s = store();
    let row = saved(&mut s, "row", vec![range(6, 10); 3]);
    train(&mut s, row, &[0; 3].map(|_| Some(kg(40, 10))), 100);
    let r = saved(&mut s, "press", vec![range(6, 10); 3]);
    let w = s.start_lighter(r, 200).unwrap();
    let id = w.exercises[0].id;
    let w = s.swap_exercise(id, "row".into()).unwrap();
    assert_eq!(values(&w, 0), [grams(35_000, 10), grams(35_000, 10)]);
    assert_eq!(w.exercises[0].step_up, None);
    let w = s.add_exercises(vec!["row".into()]).unwrap();
    assert_eq!(values(&w, 1), [0; 3].map(|_| grams(35_000, 10)));
    assert!(!s.finish_check().unwrap().routine_changed);
    // Another day is as usual.
    s.discard_workout().unwrap();
    assert_eq!(s.offered_weights(row, false).unwrap(), [Some(42_500)]);
}

#[test]
fn back_on_the_planned_exercise_of_a_lighter_day_the_weight_is_not_cut_twice() {
    let mut s = store();
    let fixed = vec![plan(grams(60_000, 10)); 3];
    let r = saved(&mut s, "press", fixed);
    let w = s.start_lighter(r, 200).unwrap();
    let id = w.exercises[0].id;
    s.swap_exercise(id, "row".into()).unwrap();
    let w = s.swap_exercise(id, "press".into()).unwrap();
    assert_eq!(values(&w, 0), [grams(52_500, 10), grams(52_500, 10)]);
}

#[test]
fn a_shorter_day_keeps_the_first_four_and_changes_no_routine() {
    let mut s = store();
    let ids = ["press", "row", "squat", "dip", "machine"];
    let warm = RoutineExercise {
        section: Section::WarmUp,
        ..item("plank", vec![plan(reps(1))])
    };
    let mut items = vec![warm];
    items.extend(ids.map(|id| item(id, vec![plan(kg(20, 10))])));
    let r = s.save_routine(routine("A", items)).unwrap();

    let w = s.start_shorter(r, false, 100).unwrap();
    let kept: Vec<_> = w.exercises.iter().map(|e| e.exercise.id.clone()).collect();
    assert_eq!(kept, ["plank", "press", "row", "squat", "dip"]);

    // What was left out is not missed, and not taken out of the routine.
    let check = s.finish_check().unwrap();
    assert!(!check.routine_changed);
    assert_eq!(check.undone, 4);
    let set = w.exercises[1].sets[0].id;
    s.complete_set(set, 101).unwrap();
    s.add_exercises(vec!["machine".into()]).unwrap();
    s.finish_workout("A".into(), String::new(), 102, true)
        .unwrap();
    assert_eq!(s.routines().unwrap()[0].exercises.len(), 6);
}
