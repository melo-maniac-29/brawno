//! The awkward cases of what training says back. Every answer here is worked out by hand.
mod common;
use common::*;
use fit_core::*;

/// Row is done with help, machine with the body alone, dip with weight added, plank is a hold.
const MORE: &str = r#"{"plank":"Duration","dip":"BodyweightAdded","row":"BodyweightAssisted","machine":"BodyweightReps"}"#;
const HOUR: i64 = 3_600_000;
const DAY: i64 = 24 * HOUR;
/// Monday 28 December 2026, 00:00 UTC.
const DEC_28: i64 = 20_815 * DAY;
const JAN_4: i64 = DEC_28 + 7 * DAY;

fn gym() -> Store {
    let mut s = Store::open(":memory:").unwrap();
    s.sync_catalog(CATALOG, MORE, COMMON).unwrap();
    s
}
fn hold(seconds: i64) -> Values {
    Values {
        duration_s: Some(seconds),
        ..Default::default()
    }
}
fn times(reps: i64) -> Values {
    Values {
        reps: Some(reps),
        ..Default::default()
    }
}
/// Starts a workout with these sets of one exercise, none done.
fn begin(s: &mut Store, start: i64, id: &str, sets: &[Values]) -> Workout {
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
        w = s
            .set_values(w.exercises[0].sets[i].id, values.clone())
            .unwrap();
    }
    w
}
fn session(s: &mut Store, start: i64, id: &str, sets: &[Values]) -> i64 {
    begin(s, start, id, sets);
    finish_all(s, start + 30 * 60_000)
}
/// The first set of a finished workout becomes a warm-up.
fn warm_up_first(s: &mut Store, id: i64) {
    let mut w = s.workout(id).unwrap();
    w.exercises[0].sets[0].set_type = SetType::WarmUp;
    s.edit_workout(w).unwrap();
}
fn pounds(s: &mut Store, on: bool) {
    let mut settings = s.first_settings(false, false).unwrap();
    settings.pounds = on;
    s.save_settings(settings).unwrap();
}
/// Eight weeks of the same, the last at `latest`.
fn eight(s: &mut Store, latest: i64, id: &str, set: Values) -> Option<Stuck> {
    for i in (0..8).rev() {
        session(s, latest - i * 7 * DAY, id, std::slice::from_ref(&set));
    }
    s.stuck(id, latest).unwrap()
}

#[test]
fn the_same_workout_last_time_is_the_finished_trained_one_before() {
    let mut s = gym();
    let id = upper(&mut s);
    s.start_workout(Some(id), DEC_28).unwrap();
    let first = finish_all(&mut s, DEC_28 + HOUR);
    // One with warm-ups alone is not a time.
    s.start_workout(Some(id), DEC_28 + DAY).unwrap();
    let w = finish_all(&mut s, DEC_28 + DAY + HOUR);
    let mut all_light = s.workout(w).unwrap();
    for set in all_light.exercises.iter_mut().flat_map(|e| &mut e.sets) {
        set.set_type = SetType::WarmUp;
    }
    s.edit_workout(all_light).unwrap();
    // The plan changes to three sets of one exercise, and it is done twice on one day.
    s.save_routine(Routine {
        id,
        ..routine("Upper", vec![item("press", vec![plan(kg(20, 10)); 3])])
    })
    .unwrap();
    s.start_workout(Some(id), JAN_4 + 8 * HOUR).unwrap();
    let morning = finish_all(&mut s, JAN_4 + 9 * HOUR);
    s.start_workout(Some(id), JAN_4 + 18 * HOUR).unwrap();
    let evening = finish_all(&mut s, JAN_4 + 19 * HOUR);
    let last = |s: &Store, id| s.same_as_last(id).unwrap().unwrap();
    // 3 of press and 2 of row, then 3 of press.
    assert_eq!(
        (last(&s, morning).started_ms, last(&s, morning).sets),
        (DEC_28, 5)
    );
    assert_eq!(last(&s, morning).sets_now, 3);
    assert_eq!(last(&s, evening).started_ms, JAN_4 + 8 * HOUR);
    assert_eq!(s.same_as_last(first).unwrap(), None);
}

#[test]
fn weeks_across_a_clock_change_and_a_new_year() {
    let mut s = gym();
    // The clocks go forward in the week before: it is an hour short.
    let weeks = vec![JAN_4, DEC_28, DEC_28 - 7 * DAY + HOUR];
    session(&mut s, DEC_28 - HOUR, "press", &[kg(20, 10)]);
    session(&mut s, DEC_28, "press", &[kg(20, 10)]);
    session(&mut s, DEC_28 + 4 * DAY, "press", &[kg(20, 10)]); // 1 January
    session(&mut s, DEC_28 + 4 * DAY + 9 * HOUR, "press", &[kg(20, 10)]);
    session(&mut s, JAN_4 - 60_000, "press", &[kg(20, 10)]); // Sunday 23:59
    let open = begin(&mut s, JAN_4 + HOUR, "press", &[kg(20, 10)]);
    s.complete_set(open.exercises[0].sets[0].id, JAN_4 + HOUR)
        .unwrap();
    let g = s.going(weeks).unwrap();
    // The one not finished counts nowhere.
    assert_eq!((g.workouts, g.weeks, g.in_a_row), (5, vec![1, 4, 0], 2));
    let t = s.totals(DEC_28, JAN_4 + 7 * DAY).unwrap();
    assert_eq!((t.workouts, t.sets, t.minutes), (4, 4, 120));
}

#[test]
fn sets_for_each_part_count_holds_and_follow_a_changed_plan() {
    let mut s = gym();
    session(&mut s, DEC_28, "plank", &[hold(60), hold(60), hold(45)]);
    let w = session(&mut s, DEC_28 + DAY, "squat", &[kg(20, 10), kg(50, 5)]);
    warm_up_first(&mut s, w);
    begin(&mut s, DEC_28 + 2 * DAY, "press", &[kg(20, 10)]);
    let done = s.exercise_sets(DEC_28, JAN_4).unwrap();
    let got: Vec<_> = done.iter().map(|d| (d.group.as_str(), d.sets)).collect();
    assert_eq!(got, vec![("Core", 3), ("Legs", 1)]);
    s.discard_workout().unwrap();

    let id = upper(&mut s);
    let days: Vec<i64> = (0..8).map(|d| DEC_28 + d * DAY).collect();
    let dates: Vec<String> = [
        "2026-12-28",
        "2026-12-29",
        "2026-12-30",
        "2026-12-31",
        "2027-01-01",
        "2027-01-02",
        "2027-01-03",
    ]
    .map(String::from)
    .into();
    let week = s
        .save_week(
            Week {
                id: 0,
                name: "Mine".into(),
                days: vec![Some(id), None, None, None, None, None, None],
                active: false,
            },
            "2026-12-28".into(),
        )
        .unwrap();
    s.use_week(week, "2026-12-28".into()).unwrap();
    // A warm-up in the plan is no share of it.
    let mut warm = plan(kg(10, 10));
    warm.set_type = SetType::WarmUp;
    s.save_routine(Routine {
        id,
        ..routine("Upper", vec![item("press", vec![warm, plan(kg(20, 10))])])
    })
    .unwrap();
    let planned = s.planned_sets(days, dates, 0).unwrap();
    assert_eq!(
        planned,
        vec![GroupSets {
            group: "Chest".into(),
            sets: 1
        }]
    );
}

#[test]
fn bests_for_help_holds_and_body_weight() {
    let mut s = gym();
    // With help, less is the best. A hold grows longer. Alone, more times.
    session(&mut s, DEC_28, "row", &[kg(30, 8)]);
    session(&mut s, DEC_28 + 1, "plank", &[hold(60)]);
    session(&mut s, DEC_28 + 2, "machine", &[times(10)]);
    session(&mut s, DEC_28 + 3, "dip", &[times(8)]);
    assert!(s.bests(0, i64::MAX).unwrap().is_empty());
    session(&mut s, DEC_28 + DAY, "row", &[kg(35, 8)]); // more help: nothing
    session(&mut s, JAN_4, "row", &[kg(25, 8)]);
    session(&mut s, JAN_4 + 1, "plank", &[hold(75)]);
    session(&mut s, JAN_4 + 2, "machine", &[times(12)]);
    session(&mut s, JAN_4 + 3, "dip", &[kg(5, 6)]);
    // Heavier, but a warm-up.
    let light = session(&mut s, JAN_4 + DAY, "dip", &[kg(40, 3), kg(5, 6)]);
    warm_up_first(&mut s, light);
    pounds(&mut s, true);
    let found: Vec<_> = s
        .bests(0, i64::MAX)
        .unwrap()
        .iter()
        .map(|b| (b.exercise.id.clone(), b.kind, b.value))
        .collect();
    use RecordKind::*;
    assert_eq!(
        found,
        vec![
            ("dip".into(), HeaviestWeight, 5_000),
            ("machine".into(), MostReps, 12),
            ("plank".into(), LongestDuration, 75),
            ("row".into(), LeastAssistance, 25_000),
        ]
    );
}

#[test]
fn the_heaviest_is_the_set_with_the_most_times_at_it() {
    let mut s = gym();
    session(&mut s, DEC_28, "press", &[kg(20, 8)]);
    let second = session(&mut s, JAN_4, "press", &[kg(20, 10)]);
    session(&mut s, JAN_4 + DAY, "press", &[kg(20, 10)]);
    let heaviest = s.exercise_records("press").unwrap().remove(0);
    assert_eq!(
        (heaviest.value, heaviest.set, heaviest.workout_id),
        (20_000, kg(20, 10), second),
        "the first time it was done that often"
    );
    session(&mut s, DEC_28 + 1, "row", &[kg(30, 5)]);
    session(&mut s, JAN_4 + 1, "row", &[kg(30, 9)]);
    assert_eq!(s.exercise_records("row").unwrap()[0].set, kg(30, 9));
}

#[test]
fn stuck_for_holds_help_and_body_weight() {
    let found = eight(&mut gym(), JAN_4, "plank", hold(60)).unwrap();
    // The eight are seven weeks from first to last: 16 November to 4 January.
    assert_eq!((found.weeks, found.since_ms), (7, JAN_4 - 49 * DAY));
    assert_eq!((found.set, found.smaller_step_grams), (hold(60), None));
    assert_eq!(
        eight(&mut gym(), JAN_4, "machine", times(12))
            .unwrap()
            .weeks,
        7
    );
    let helped = eight(&mut gym(), JAN_4, "row", kg(30, 8)).unwrap();
    assert_eq!((helped.weeks, helped.smaller_step_grams), (7, None));

    // Of the sets of a day, the one with the least help is its best.
    let mut s = gym();
    for i in 0..8 {
        session(&mut s, JAN_4 - i * 7 * DAY, "row", &[kg(30, 8), kg(25, 8)]);
    }
    assert_eq!(s.stuck("row", JAN_4).unwrap().unwrap().set, kg(25, 8));

    // Less help is moving on.
    let mut s = gym();
    eight(&mut s, JAN_4, "row", kg(30, 8));
    session(&mut s, JAN_4 + 7 * DAY, "row", &[kg(25, 8)]);
    assert!(s.stuck("row", JAN_4 + 7 * DAY).unwrap().is_none());
    // A longer hold is too.
    let mut s = gym();
    eight(&mut s, JAN_4, "plank", hold(60));
    session(&mut s, JAN_4 + 7 * DAY, "plank", &[hold(61)]);
    assert!(s.stuck("plank", JAN_4 + 7 * DAY).unwrap().is_none());
    // A heavier warm-up is not, and a month and a day without it says nothing.
    let mut s = gym();
    eight(&mut s, JAN_4, "press", kg(40, 8));
    let w = session(&mut s, JAN_4 + 7 * DAY, "press", &[kg(60, 3), kg(40, 8)]);
    warm_up_first(&mut s, w);
    assert_eq!(s.stuck("press", JAN_4 + 7 * DAY).unwrap().unwrap().weeks, 8);
    assert!(s.stuck("press", JAN_4 + 36 * DAY).unwrap().is_none());
}

#[test]
fn stuck_over_a_clock_change_and_twice_in_a_day() {
    // Three weeks less the hour the clocks take: still three weeks.
    let mut s = gym();
    for i in 0..4 {
        session(&mut s, DEC_28 - 40 * DAY + i * DAY, "press", &[kg(30, 8)]);
    }
    let starts = [0, 7 * DAY, 14 * DAY, 21 * DAY - HOUR];
    for at in starts {
        session(&mut s, DEC_28 + at, "press", &[kg(40, 8)]);
    }
    let found = s.stuck("press", DEC_28 + 21 * DAY).unwrap().unwrap();
    assert_eq!((found.weeks, found.since_ms), (3, DEC_28));
    // Eight times in four days is no stretch of weeks.
    let mut s = gym();
    for i in 0..8 {
        session(&mut s, DEC_28 + i * 12 * HOUR, "press", &[kg(40, 8)]);
    }
    assert!(s.stuck("press", DEC_28 + 4 * DAY).unwrap().is_none());
}

#[test]
fn a_smaller_step_can_be_loaded_after_the_unit_changes() {
    // 40 kg is 88.18 lb. 2.5 lb on, on the nearest 2.5, is 90 lb: 40 823 g.
    let mut s = gym();
    pounds(&mut s, true);
    let found = eight(&mut s, JAN_4, "press", kg(40, 8)).unwrap();
    assert_eq!(found.smaller_step_grams, Some(40_823));
    // 100 lb is 45.36 kg. 1 kg on, on the nearest half, is 46.5 kg.
    let mut s = gym();
    let set = Values {
        weight_grams: Some(45_359),
        reps: Some(8),
        ..Default::default()
    };
    let found = eight(&mut s, JAN_4, "press", set).unwrap();
    assert_eq!(found.smaller_step_grams, Some(46_500));
}

#[test]
fn the_next_weight_follows_the_unit_the_help_and_the_plan() {
    let mut range = plan(kg(40, 8));
    range.target.weight_grams = None;
    range.reps_max = Some(10);
    let done = |s: &mut Store, id: &str| {
        let r = s
            .save_routine(routine(id, vec![item(id, vec![range.clone(); 2])]))
            .unwrap();
        s.start_workout(Some(r), DEC_28).unwrap();
        let w = s.active_workout().unwrap().unwrap();
        for set in &w.exercises[0].sets {
            s.set_values(set.id, kg(40, 10)).unwrap();
        }
        finish_all(s, DEC_28 + HOUR);
        r
    };
    // Help goes down: 40 to 37.5 kg.
    let mut s = gym();
    done(&mut s, "row");
    assert_eq!(s.next_weight("row").unwrap(), Some(37_500));
    // 88.18 lb and 5 lb, on the nearest 2.5, is 92.5 lb: 41 957 g.
    let mut s = gym();
    let r = done(&mut s, "press");
    pounds(&mut s, true);
    assert_eq!(s.next_weight("press").unwrap(), Some(41_957));
    // The plan now asks for three sets; two were done.
    s.save_routine(Routine {
        id: r,
        ..routine("press", vec![item("press", vec![range.clone(); 3])])
    })
    .unwrap();
    assert_eq!(s.next_weight("press").unwrap(), None);
}

#[test]
fn the_rest_taken_leaves_out_every_warm_up() {
    let mut s = gym();
    // Five times, five pauses of 120 s in the workout part, and five of 30 s while warming up
    // with the same exercise.
    let mut warm = item("press", vec![plan(kg(5, 10)); 6]);
    warm.section = Section::WarmUp;
    // And nine warm-up sets ticked 20 s apart, in the workout part itself.
    let mut light = plan(kg(10, 10));
    light.set_type = SetType::WarmUp;
    let mut sets = vec![light; 9];
    sets.extend(vec![plan(kg(20, 10)); 6]);
    let r = s
        .save_routine(routine("A", vec![warm, item("press", sets)]))
        .unwrap();
    let mut last = 0;
    for day in 0..5 {
        let at = DEC_28 + day * DAY;
        s.start_workout(Some(r), at).unwrap();
        let w = s.active_workout().unwrap().unwrap();
        // One clock through the workout: a tick is never earlier than the one before.
        let mut second = 0;
        for e in &w.exercises {
            for set in &e.sets {
                second += match (e.section, set.set_type) {
                    (Section::WarmUp, _) => 30,
                    (_, SetType::WarmUp) => 20,
                    _ => 120,
                };
                s.set_values(set.id, kg(20, 10)).unwrap();
                s.complete_set(set.id, at + second * 1000).unwrap();
            }
        }
        last = s
            .finish_workout("A".into(), String::new(), at + HOUR, false)
            .unwrap();
    }
    for e in s.workout(last).unwrap().exercises {
        println!(
            "{:?} {:?}",
            e.section,
            e.sets
                .iter()
                .map(|x| (
                    x.set_type,
                    x.done_at_ms.map(|t| (t - DEC_28 - 4 * DAY) / 1000)
                ))
                .collect::<Vec<_>>()
        );
    }
    assert_eq!(s.rest_taken("press").unwrap(), Some(120));
    let rests: Vec<_> = s
        .rests_of(last)
        .unwrap()
        .iter()
        .map(|r| r.seconds)
        .collect();
    assert_eq!(rests, vec![120]);
}

#[test]
fn sets_ticked_together_or_long_apart_say_nothing_of_a_rest() {
    for gap in [2, 11 * 60] {
        let mut s = gym();
        for day in 0..5 {
            let at = DEC_28 + day * DAY;
            let w = begin(&mut s, at, "press", &vec![kg(20, 10); 6]);
            for (i, set) in w.exercises[0].sets.iter().enumerate() {
                s.complete_set(set.id, at + i as i64 * gap * 1000).unwrap();
            }
            s.finish_workout("A".into(), String::new(), at + 2 * HOUR, false)
                .unwrap();
        }
        assert_eq!(s.rest_taken("press").unwrap(), None, "{gap} s apart");
    }
}

#[test]
fn the_best_for_each_number_of_times() {
    let mut s = gym();
    // A warm-up is no best, and of two alike the first keeps it.
    let first = session(&mut s, DEC_28, "press", &[kg(60, 5), kg(20, 10), kg(22, 8)]);
    warm_up_first(&mut s, first);
    let second = session(&mut s, JAN_4, "press", &[kg(20, 10), kg(25, 8)]);
    let found = |s: &Store, id: &str| -> Vec<(i64, i64, i64)> {
        s.records_by_times(id)
            .unwrap()
            .iter()
            .map(|r| (r.set.reps.unwrap(), r.value, r.workout_id))
            .collect()
    };
    assert_eq!(
        found(&s, "press"),
        vec![(8, 25_000, second), (10, 20_000, first)]
    );
    // With help, the least of it.
    let a = session(&mut s, DEC_28 + DAY, "row", &[kg(20, 8), kg(15, 8)]);
    session(&mut s, JAN_4 + DAY, "row", &[kg(18, 8)]);
    assert_eq!(found(&s, "row"), vec![(8, 15_000, a)]);
    // No added weight is no best, and a hold or the body alone has no weight to compare.
    session(&mut s, DEC_28 + 2 * DAY, "dip", &[times(10)]);
    session(&mut s, DEC_28 + 3 * DAY, "machine", &[times(10)]);
    session(&mut s, DEC_28 + 4 * DAY, "plank", &[hold(60)]);
    assert!(found(&s, "dip").is_empty() && found(&s, "machine").is_empty());
    assert!(found(&s, "plank").is_empty());
}
