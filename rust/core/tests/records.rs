//! Records and progress, always worked out from history.
mod common;
use common::*;
use fit_core::RecordKind::*;
use fit_core::*;

const MORE_KINDS: &str = r#"{"plank":"Duration","dip":"BodyweightAdded","row":"BodyweightAssisted","squat":"DistanceDuration","machine":"BodyweightReps"}"#;

/// Starts a workout with these sets of one exercise, none done yet.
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

/// Does every set in order and finishes.
fn session(s: &mut Store, start: i64, id: &str, sets: &[Values]) -> i64 {
    begin(s, start, id, sets);
    finish_all(s, start + 100)
}

fn records(w: &Workout) -> Vec<Vec<RecordKind>> {
    w.exercises
        .iter()
        .flat_map(|e| e.sets.iter().map(|s| s.records.clone()))
        .collect()
}

/// The records of each set of a second workout after a first one.
fn after(id: &str, first: &[Values], second: &[Values]) -> Vec<Vec<RecordKind>> {
    let mut s = store();
    s.sync_catalog(CATALOG, MORE_KINDS, COMMON).unwrap();
    session(&mut s, 1000, id, first);
    let second = session(&mut s, 2000, id, second);
    records(&s.workout(second).unwrap())
}

fn reps(reps: i64) -> Values {
    Values {
        reps: Some(reps),
        ..Default::default()
    }
}
fn time(seconds: i64, metres: Option<i64>) -> Values {
    Values {
        duration_s: Some(seconds),
        distance_m: metres,
        ..Default::default()
    }
}

#[test]
fn past_sets_say_what_kind_each_was() {
    let mut s = store();
    let w = begin(&mut s, 1000, "press", &[kg(10, 10), kg(20, 8), kg(20, 6)]);
    let id = finish_all(&mut s, 1100);
    let mut finished = s.workout(id).unwrap();
    assert_eq!(finished.id, w.id);
    finished.exercises[0].sets[0].set_type = SetType::WarmUp;
    finished.exercises[0].sets[2].set_type = SetType::Failure;
    s.edit_workout(finished).unwrap();
    let past = s.exercise_history("press", None, 10).unwrap();
    assert_eq!(past[0].sets, [kg(10, 10), kg(20, 8), kg(20, 6)]);
    assert_eq!(
        past[0].set_types,
        [SetType::WarmUp, SetType::Normal, SetType::Failure]
    );
}

#[test]
fn the_first_workout_with_an_exercise_is_a_start() {
    let mut s = store();
    let id = session(&mut s, 1000, "press", &[kg(20, 10), kg(30, 10)]);
    assert_eq!(records(&s.workout(id).unwrap()), [vec![], vec![]]);
}

#[test]
fn equal_is_not_a_record_and_more_is() {
    assert_eq!(
        after(
            "press",
            &[kg(100, 5)],
            &[kg(100, 5), kg(105, 5), kg(105, 5)]
        ),
        [vec![], vec![HeaviestWeight, OneRepMax, SetVolume], vec![]]
    );
}

#[test]
fn the_same_weight_for_more_reps_is_not_a_weight_record() {
    assert_eq!(
        after("press", &[kg(100, 5)], &[kg(100, 6)]),
        [vec![OneRepMax, SetVolume]]
    );
}

#[test]
fn one_rep_max_stops_at_twelve_reps_and_is_the_weight_at_one() {
    // 100 kg at 1 is 100; 90 kg at 4 is 102; 50 kg at 13 has none, however many.
    assert_eq!(
        after("press", &[kg(100, 1)], &[kg(90, 4), kg(50, 13)]),
        [vec![OneRepMax, SetVolume], vec![SetVolume]]
    );
}

#[test]
fn warm_ups_neither_earn_nor_set_the_bar() {
    let mut s = store();
    s.start_workout(None, 1000).unwrap();
    let w = s.add_exercises(vec!["press".into()]).unwrap();
    let id = w.exercises[0].sets[0].id;
    s.set_values(id, kg(20, 10)).unwrap();
    s.complete_set(id, 1001).unwrap();
    let first = s
        .finish_workout("A".into(), String::new(), 1100, false)
        .unwrap();
    let mut edited = s.workout(first).unwrap();
    let mut heavy = edited.exercises[0].sets[0].clone();
    heavy.id = 0;
    heavy.set_type = SetType::WarmUp;
    heavy.values = kg(200, 10);
    edited.exercises[0].sets.push(heavy);
    s.edit_workout(edited).unwrap();

    let second = session(&mut s, 2000, "press", &[kg(30, 10)]);
    assert_eq!(
        records(&s.workout(second).unwrap()),
        [vec![HeaviestWeight, OneRepMax, SetVolume]]
    );
    let mut edited = s.workout(second).unwrap();
    edited.exercises[0].sets[0].set_type = SetType::WarmUp;
    s.edit_workout(edited).unwrap();
    assert_eq!(records(&s.workout(second).unwrap()), [vec![]]);
}

#[test]
fn each_kind_has_its_own_records() {
    assert_eq!(
        after("machine", &[reps(10)], &[reps(10), reps(11)]),
        [vec![], vec![MostReps]]
    );
    // Added weight: bodyweight alone counts as nothing added. No one-rep max or volume.
    assert_eq!(
        after("dip", &[reps(8)], &[kg(10, 8), kg(5, 9)]),
        [vec![HeaviestWeight], vec![MostReps]]
    );
    // Assistance: less is better, and a set without a number says nothing.
    assert_eq!(
        after("row", &[kg(30, 8)], &[reps(5), kg(35, 8), kg(20, 8)]),
        [vec![], vec![], vec![LeastAssistance]]
    );
    assert_eq!(
        after(
            "plank",
            &[time(30, None)],
            &[time(30, None), time(31, None)]
        ),
        [vec![], vec![LongestDuration]]
    );
    assert_eq!(
        after(
            "squat",
            &[time(300, Some(1000))],
            &[time(290, Some(1100)), time(400, Some(900))]
        ),
        [vec![LongestDistance], vec![LongestDuration]]
    );
}

#[test]
fn a_record_needs_something_to_beat() {
    // Nothing earlier had a weight, so the first weight is a start.
    assert_eq!(
        after("press", &[reps(8)], &[kg(20, 8), kg(25, 8)]),
        [vec![], vec![HeaviestWeight, OneRepMax, SetVolume]]
    );
}

#[test]
fn a_live_workout_says_so_at_once_in_the_order_things_were_done() {
    let mut s = store();
    session(&mut s, 1000, "press", &[kg(20, 10)]);
    let w = begin(&mut s, 2000, "press", &[kg(30, 10), kg(25, 10)]);
    assert_eq!(records(&w), [vec![], vec![]]);
    let (heavy, light) = (w.exercises[0].sets[0].id, w.exercises[0].sets[1].id);
    let all = vec![HeaviestWeight, OneRepMax, SetVolume];
    let w = s.complete_set(light, 2001).unwrap();
    assert_eq!(records(&w), [vec![], all.clone()]);
    let w = s.complete_set(heavy, 2002).unwrap();
    assert_eq!(records(&w), [all.clone(), all.clone()]);
    assert_eq!(s.active_workout().unwrap().unwrap(), w);
    let w = s.undo_set(light).unwrap();
    assert_eq!(records(&w), [all, vec![]]);
}

#[test]
fn a_swapped_exercise_is_judged_as_itself() {
    let mut s = store();
    session(&mut s, 1000, "press", &[kg(20, 10)]);
    session(&mut s, 1500, "machine", &[kg(60, 10)]);
    let w = begin(&mut s, 2000, "press", &[kg(30, 10), kg(30, 10)]);
    s.complete_set(w.exercises[0].sets[0].id, 2001).unwrap();
    let w = s
        .swap_exercise(w.exercises[0].id, "machine".into())
        .unwrap();
    let other = w.exercises[1].sets[0].id;
    s.set_values(other, kg(50, 10)).unwrap();
    let w = s.complete_set(other, 2002).unwrap();
    assert!(records(&w)[1].is_empty());
}

#[test]
fn editing_an_old_workout_changes_later_ones() {
    let mut s = store();
    let first = session(&mut s, 1000, "press", &[kg(20, 10)]);
    let second = session(&mut s, 2000, "press", &[kg(30, 10)]);
    assert!(!records(&s.workout(second).unwrap())[0].is_empty());
    // What came later says nothing about the earlier one.
    session(&mut s, 3000, "press", &[kg(90, 10)]);
    assert!(!records(&s.workout(second).unwrap())[0].is_empty());

    let mut edited = s.workout(first).unwrap();
    edited.exercises[0].sets[0].values = kg(40, 10);
    s.edit_workout(edited).unwrap();
    assert_eq!(records(&s.workout(second).unwrap()), [vec![]]);
    s.delete_workout(first).unwrap();
    assert_eq!(records(&s.workout(second).unwrap()), [vec![]]);
}

#[test]
fn a_catalogue_that_changes_a_kind_breaks_nothing() {
    let mut s = store();
    session(&mut s, 1000, "press", &[kg(20, 10)]);
    let id = session(&mut s, 2000, "press", &[kg(30, 10)]);
    s.sync_catalog(
        CATALOG,
        r#"{"press":"Duration","dip":"BodyweightAdded"}"#,
        "[]",
    )
    .unwrap();
    assert_eq!(records(&s.workout(id).unwrap()), [vec![]]);
    assert!(s.exercise_records("press").unwrap().is_empty());
    assert_eq!(s.exercise_progress("press", 0).unwrap().len(), 2);
}

#[test]
fn the_best_of_each_kind_with_the_workout_that_first_did_it() {
    let mut s = store();
    assert!(s.exercise_records("press").unwrap().is_empty());
    assert!(s.exercise_records("nothing").is_err());
    let first = session(&mut s, 1000, "press", &[kg(100, 1), kg(80, 10)]);
    let second = session(&mut s, 2000, "press", &[kg(100, 1), kg(60, 20)]);
    let found: Vec<_> = s
        .exercise_records("press")
        .unwrap()
        .into_iter()
        .map(|r| (r.kind, r.value, r.workout_id, r.started_ms, r.set))
        .collect();
    assert_eq!(
        found,
        [
            (HeaviestWeight, 100_000, first, 1000, kg(100, 1)),
            // Epley: 80 × (1 + 10 / 30), in whole grams.
            (OneRepMax, 106_667, first, 1000, kg(80, 10)),
            (SetVolume, 1_200_000, second, 2000, kg(60, 20)),
        ]
    );
}

#[test]
fn progress_has_one_point_for_each_workout_oldest_first() {
    let mut s = store();
    let first = session(&mut s, 1000, "press", &[kg(100, 1), kg(80, 10)]);
    let second = session(&mut s, 2000, "press", &[kg(90, 13)]);
    let points = s.exercise_progress("press", 0).unwrap();
    assert_eq!(
        points[0],
        ProgressPoint {
            workout_id: first,
            started_ms: 1000,
            weight_grams: Some(100_000),
            weight_reps: Some(1),
            one_rep_max_grams: Some(106_667),
            volume: Some(900_000),
            reps: Some(10),
            duration_s: None,
            distance_m: None,
        }
    );
    assert_eq!(points[1].workout_id, second);
    assert_eq!(points[1].one_rep_max_grams, None);
    assert_eq!(s.exercise_progress("press", 1001).unwrap(), points[1..]);

    s.sync_catalog(CATALOG, MORE_KINDS, COMMON).unwrap();
    session(&mut s, 3000, "row", &[kg(30, 8), kg(20, 6)]);
    let point = &s.exercise_progress("row", 0).unwrap()[0];
    assert_eq!(
        (
            point.weight_grams,
            point.reps,
            point.volume,
            point.one_rep_max_grams
        ),
        (Some(20_000), Some(8), None, None)
    );
}

#[test]
fn history_comes_in_pages() {
    let mut s = store();
    for start in [1000, 2000, 3000] {
        session(&mut s, start, "press", &[kg(20, 10)]);
    }
    let page = s.exercise_history("press", None, 2).unwrap();
    assert_eq!(
        page.iter().map(|p| p.started_ms).collect::<Vec<_>>(),
        [3000, 2000]
    );
    let last = page.last().unwrap();
    let rest = s
        .exercise_history("press", Some((last.started_ms, last.workout_id)), 2)
        .unwrap();
    assert_eq!(
        rest.iter().map(|p| p.started_ms).collect::<Vec<_>>(),
        [1000]
    );
}

#[test]
fn the_most_done_exercises() {
    let mut s = store();
    session(&mut s, 1000, "squat", &[kg(60, 5), kg(60, 5), kg(60, 5)]);
    session(&mut s, 2000, "press", &[kg(20, 10)]);
    session(&mut s, 3000, "press", &[kg(20, 10)]);
    session(&mut s, 4000, "row", &[kg(40, 10)]);
    let found = |s: &Store, from, limit| -> Vec<(String, i64)> {
        s.most_done(from, limit)
            .unwrap()
            .into_iter()
            .map(|d| (d.exercise.id, d.workouts))
            .collect()
    };
    // Equal counts: the one done latest first.
    assert_eq!(
        found(&s, 0, 10),
        [("press".into(), 2), ("row".into(), 1), ("squat".into(), 1)]
    );
    assert_eq!(found(&s, 2500, 1), [("row".into(), 1)]);
}

#[test]
fn sets_for_each_muscle_in_a_span() {
    let mut s = store();
    session(&mut s, 1000, "press", &[kg(20, 10), kg(20, 10)]);
    session(&mut s, 2000, "row", &[kg(40, 10)]);
    session(&mut s, 3000, "squat", &[kg(60, 5)]);
    let id = session(&mut s, 4000, "press", &[kg(20, 10), kg(20, 10)]);
    let mut edited = s.workout(id).unwrap();
    edited.exercises[0].sets[0].set_type = SetType::WarmUp;
    s.edit_workout(edited).unwrap();
    // Running workouts are not counted.
    let w = begin(&mut s, 4500, "press", &[kg(20, 10)]);
    s.complete_set(w.exercises[0].sets[0].id, 4501).unwrap();
    let found: Vec<_> = s
        .muscle_sets(2000, 5000)
        .unwrap()
        .into_iter()
        .map(|m| (m.muscle, m.sets))
        .collect();
    assert_eq!(
        found,
        [
            ("Chest".into(), 1),
            ("Quads".into(), 1),
            // The muscle that does most, not the first one named.
            ("Upper Back".into(), 1),
        ]
    );
    // Each muscle is listed under the part of the body people call it.
    let groups: Vec<_> = s
        .muscle_sets(2000, 5000)
        .unwrap()
        .into_iter()
        .map(|m| m.group)
        .collect();
    assert_eq!(groups, ["Chest", "Legs", "Back"]);
    assert_eq!(s.muscle_sets(1000, 1001).unwrap()[0].sets, 2);
}
