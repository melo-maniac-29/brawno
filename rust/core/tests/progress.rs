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

/// Monday 5 January 1970, and whole weeks from it: enough for sums that take instants.
const MONDAY: i64 = 4 * DAY;
fn week(n: i64) -> i64 {
    MONDAY + n * 7 * DAY
}
/// This week first, as the app passes them.
fn weeks_back(from: i64, count: i64) -> Vec<i64> {
    (0..count).map(|i| week(from - i)).collect()
}
fn routine_session(s: &mut Store, start: i64, routine: i64) -> i64 {
    s.start_workout(Some(routine), start).unwrap();
    finish_all(s, start + 60_000)
}

#[test]
fn the_same_workout_last_time_counts_its_sets_without_warm_ups() {
    let mut s = store();
    let id = upper(&mut s);
    let first = routine_session(&mut s, DAY, id);
    assert_eq!(s.same_as_last(first).unwrap(), None);
    // Another workout between does not count.
    session(&mut s, 2 * DAY, "squat", &[kg(50, 5)]);
    s.start_workout(Some(id), 3 * DAY).unwrap();
    let w = s.active_workout().unwrap().unwrap();
    s.add_set(w.exercises[0].id).unwrap();
    let second = finish_all(&mut s, 3 * DAY + 60_000);
    assert_eq!(
        s.same_as_last(second).unwrap(),
        Some(LastSame {
            started_ms: DAY,
            sets: 5,
            sets_now: 6
        })
    );
    let mut edited = s.workout(second).unwrap();
    edited.exercises[0].sets[0].set_type = SetType::WarmUp;
    s.edit_workout(edited).unwrap();
    assert_eq!(s.same_as_last(second).unwrap().unwrap().sets_now, 5);
}

#[test]
fn going_counts_workouts_weeks_since_the_first_and_weeks_in_a_row() {
    let mut s = store();
    let none = s.going(weeks_back(20, 30)).unwrap();
    assert_eq!((none.workouts, none.weeks, none.in_a_row), (0, vec![], 0));
    // One workout: one week, and no run of weeks yet.
    session(&mut s, week(18) + DAY, "press", &[kg(20, 10)]);
    let one = s.going(weeks_back(18, 30)).unwrap();
    assert_eq!((one.workouts, one.weeks, one.in_a_row), (1, vec![1], 1));
    session(&mut s, week(18) + 3 * DAY, "press", &[kg(20, 10)]);
    session(&mut s, week(20), "press", &[kg(20, 10)]);
    let g = s.going(weeks_back(20, 30)).unwrap();
    assert_eq!((g.workouts, g.weeks, g.in_a_row), (3, vec![2, 0, 1], 1));
    // After a long break only the last twelve weeks are shown, and all workouts counted.
    let far = s.going(weeks_back(60, 60)).unwrap();
    assert_eq!((far.workouts, far.weeks, far.in_a_row), (3, vec![0; 12], 0));
}

#[test]
fn a_warm_up_alone_is_not_a_workout() {
    let mut s = store();
    s.start_workout(None, week(3)).unwrap();
    let w = s.add_exercises(vec!["press".into()]).unwrap();
    for set in &w.exercises[0].sets {
        s.set_values(set.id, kg(5, 10)).unwrap();
    }
    let id = finish_all(&mut s, week(3) + 100);
    let mut w = s.workout(id).unwrap();
    for set in &mut w.exercises[0].sets {
        set.set_type = SetType::WarmUp;
    }
    s.edit_workout(w).unwrap();
    assert_eq!(s.going(weeks_back(3, 5)).unwrap().workouts, 0);
    assert_eq!(
        s.totals(0, week(9)).unwrap(),
        Totals {
            workouts: 0,
            sets: 0,
            minutes: 0
        }
    );
}

#[test]
fn totals_leave_out_warm_ups() {
    let mut s = store();
    s.start_workout(None, week(1)).unwrap();
    let w = s.add_exercises(vec!["press".into()]).unwrap();
    for set in &w.exercises[0].sets {
        s.set_values(set.id, kg(20, 10)).unwrap();
    }
    let id = finish_all(&mut s, week(1) + 47 * 60_000);
    let mut w = s.workout(id).unwrap();
    let sets = w.exercises[0].sets.len() as i64;
    w.exercises[0].sets[0].set_type = SetType::WarmUp;
    s.edit_workout(w).unwrap();
    assert_eq!(
        s.totals(week(1), week(2)).unwrap(),
        Totals {
            workouts: 1,
            sets: sets - 1,
            minutes: 47
        }
    );
}

#[test]
fn sets_for_each_part_are_set_against_the_week_in_use() {
    let mut s = store();
    let id = upper(&mut s);
    let days: Vec<i64> = (0..8).map(|d| week(1) + d * DAY).collect();
    let dates: Vec<String> = (12..19).map(|d| format!("1970-01-{d}")).collect();
    assert_eq!(
        s.planned_sets(days.clone(), dates.clone(), 0).unwrap(),
        vec![]
    );
    let mine = Week {
        id: 0,
        name: "Mine".into(),
        days: vec![Some(id), None, Some(id), None, None, None, None],
        active: false,
    };
    let saved = s.save_week(mine, "1970-01-12".into()).unwrap();
    s.use_week(saved, "1970-01-12".into()).unwrap();
    let planned = s.planned_sets(days.clone(), dates, 0).unwrap();
    let group = |g: &str, sets| GroupSets {
        group: g.into(),
        sets,
    };
    assert_eq!(planned, vec![group("Back", 4), group("Chest", 6)]);
    routine_session(&mut s, week(1), id);
    let done = s.exercise_sets(days[0], days[7]).unwrap();
    assert_eq!(
        done.iter()
            .map(|d| (d.exercise_id.as_str(), d.group.as_str(), d.sets))
            .collect::<Vec<_>>(),
        vec![("press", "Chest", 3), ("row", "Back", 2)]
    );
}

#[test]
fn bests_are_listed_newest_first_one_for_a_day_and_exercise() {
    let mut s = store();
    // The first time with an exercise is a start, never a best.
    session(&mut s, DAY, "press", &[kg(20, 10)]);
    assert!(s.bests(0, i64::MAX).unwrap().is_empty());
    // Heavier, and more weight and times together: one line, the heaviest.
    let second = session(&mut s, 2 * DAY, "press", &[kg(25, 10), kg(30, 10)]);
    session(&mut s, 3 * DAY, "press", &[kg(30, 10)]);
    // Only a guess and a volume beaten: still a best, said once.
    let fourth = session(&mut s, 4 * DAY, "press", &[kg(30, 12)]);
    let found = s.bests(0, i64::MAX).unwrap();
    assert_eq!(
        found
            .iter()
            .map(|b| (b.workout_id, b.kind, b.value))
            .collect::<Vec<_>>(),
        vec![
            (fourth, RecordKind::OneRepMax, 42_000),
            (second, RecordKind::HeaviestWeight, 30_000),
        ]
    );
    assert_eq!(s.bests(0, 3 * DAY).unwrap().len(), 1);
    assert_eq!(s.bests(3 * DAY, i64::MAX).unwrap()[0].workout_id, fourth);
}

#[test]
fn stuck_needs_eight_times_and_four_weeks_alike() {
    let stuck = |sets: &[(i64, i64, i64)]| {
        let mut s = store();
        for &(day, weight, reps) in sets {
            session(&mut s, day * DAY, "press", &[kg(weight, reps)]);
        }
        let now = sets.last().unwrap().0 * DAY;
        s.stuck("press", now).unwrap()
    };
    let flat = |n: i64, apart: i64, weight: i64| -> Vec<(i64, i64, i64)> {
        (0..n).map(|i| (100 + i * apart, weight, 8)).collect()
    };
    let up: Vec<(i64, i64, i64)> = (0..4).map(|i| (i * 7, 30 + i, 8)).collect();
    let mut all = up.clone();
    all.extend(flat(4, 7, 40));
    let found = stuck(&all).unwrap();
    assert_eq!(
        (found.since_ms, found.weeks, found.set),
        (100 * DAY, 3, kg(40, 8))
    );
    assert_eq!(found.smaller_step_grams, Some(41_000));
    // Seven times with it in all: too early to say anything.
    assert!(stuck(&all[1..]).is_none());
    // Less than three weeks.
    let mut quick = up.clone();
    quick.extend(flat(4, 5, 40));
    assert!(stuck(&quick).is_none());
    // A lighter day among them starts over.
    let mut light = all.clone();
    light[6].1 = 30;
    assert!(stuck(&light).is_none());
    // One time more is moving on.
    let mut more = all.clone();
    more[7].2 = 9;
    assert!(stuck(&more).is_none());
    // A small step already: none smaller to offer.
    let mut tiny: Vec<(i64, i64, i64)> = (0..4).map(|i| (i * 7, 2 + i, 8)).collect();
    tiny.extend(flat(4, 7, 8));
    assert_eq!(stuck(&tiny).unwrap().smaller_step_grams, None);
    // Not done for a month: nothing is said of then.
    let mut s = store();
    for &(day, weight, reps) in &all {
        session(&mut s, day * DAY, "press", &[kg(weight, reps)]);
    }
    assert!(s.stuck("press", 160 * DAY).unwrap().is_none());
}

#[test]
fn the_next_weight_is_said_when_every_set_reached_the_top() {
    let mut s = store();
    let mut set = plan(kg(40, 8));
    set.target.weight_grams = None;
    set.reps_max = Some(10);
    let id = s
        .save_routine(routine(
            "Range",
            vec![item("press", vec![set.clone(), set])],
        ))
        .unwrap();
    assert_eq!(s.next_weight("press").unwrap(), None);
    s.start_workout(Some(id), DAY).unwrap();
    let w = s.active_workout().unwrap().unwrap();
    for set in &w.exercises[0].sets {
        s.set_values(set.id, kg(40, 10)).unwrap();
    }
    finish_all(&mut s, DAY + 60_000);
    assert_eq!(s.next_weight("press").unwrap(), Some(42_500));
}

#[test]
fn the_rest_really_taken_needs_five_workouts_and_twenty_pauses() {
    let mut s = store();
    let workout = |s: &mut Store, day: i64| {
        let at = day * DAY;
        s.start_workout(None, at).unwrap();
        let mut w = s.add_exercises(vec!["press".into()]).unwrap();
        while w.exercises[0].sets.len() < 6 {
            w = s.add_set(w.exercises[0].id).unwrap();
        }
        // Pauses of 100, 150, 150, 160 seconds, and one of an hour that is no rest.
        for (set, second) in w.exercises[0]
            .sets
            .iter()
            .zip([0, 100, 250, 400, 560, 4200])
        {
            s.set_values(set.id, kg(20, 10)).unwrap();
            s.complete_set(set.id, at + second * 1000).unwrap();
        }
        s.finish_workout("A".into(), String::new(), at + 5_000_000, false)
            .unwrap()
    };
    for day in 1..5 {
        workout(&mut s, day);
    }
    assert_eq!(s.rest_taken("press").unwrap(), None);
    let last = workout(&mut s, 5);
    assert_eq!(s.rest_taken("press").unwrap(), Some(150));
    let row = s.workout(last).unwrap().exercises[0].id;
    assert_eq!(
        s.rests_of(last).unwrap(),
        vec![RowRest {
            workout_exercise_id: row,
            seconds: 150
        }]
    );
}

/// `cargo test --release --test progress speed -- --ignored --nocapture`
#[test]
#[ignore = "prints how long each question takes with years of history"]
fn speed_with_2000_workouts() {
    let path = std::env::temp_dir().join("brawno-speed.db");
    let _ = std::fs::remove_file(&path);
    let mut s = Store::open(path.to_str().unwrap()).unwrap();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    let id = upper(&mut s);
    let mut last = 0;
    // Three a week for thirteen years: 5 sets from the plan and 12 more.
    for i in 0..2000 {
        let at = week(i / 3) + (i % 3) * 2 * DAY + 18 * 3_600_000;
        s.start_workout(Some(id), at).unwrap();
        let w = s
            .add_exercises(vec!["squat".into(), "machine".into(), "dip".into()])
            .unwrap();
        for row in &w.exercises[2..] {
            let more = s.add_set(row.id).unwrap();
            let row = more.exercises.iter().find(|e| e.id == row.id).unwrap();
            for set in &row.sets {
                s.set_values(set.id, kg(20 + i / 100, 8)).unwrap();
            }
        }
        let w = s.active_workout().unwrap().unwrap();
        let mut second = 0;
        for set in w.exercises.iter().flat_map(|e| &e.sets) {
            if set.values.reps.is_none() {
                s.set_values(set.id, kg(20, 8)).unwrap();
            }
            second += 150;
            s.complete_set(set.id, at + second * 1000).unwrap();
        }
        last = s
            .finish_workout("Upper".into(), String::new(), at + 2_800_000, false)
            .unwrap();
    }
    let now = week(667);
    let sets: i64 = s.totals(0, now).unwrap().sets;
    println!("{sets} sets");
    let time = |name: &str, call: &dyn Fn()| {
        let from = std::time::Instant::now();
        call();
        println!("{name}: {:.1} ms", from.elapsed().as_secs_f64() * 1000.0);
    };
    let month = now - 30 * DAY;
    let days: Vec<i64> = (0..8).map(|d| week(666) + d * DAY).collect();
    let dates: Vec<String> = (1..8).map(|d| format!("1982-10-0{d}")).collect();
    time("same_as_last", &|| {
        std::hint::black_box(s.same_as_last(last).unwrap())
    });
    time("going", &|| {
        std::hint::black_box(s.going(weeks_back(666, 520)).unwrap())
    });
    time("most_done 8 weeks", &|| {
        std::hint::black_box(s.most_done(now - 56 * DAY, 3).unwrap())
    });
    time("exercise_progress 3 months", &|| {
        std::hint::black_box(s.exercise_progress("squat", now - 92 * DAY).unwrap())
    });
    time("planned_sets", &|| {
        std::hint::black_box(s.planned_sets(days.clone(), dates.clone(), 0).unwrap())
    });
    time("exercise_sets month", &|| {
        std::hint::black_box(s.exercise_sets(month, now).unwrap())
    });
    time("totals month", &|| {
        std::hint::black_box(s.totals(month, now).unwrap())
    });
    time("totals year", &|| {
        std::hint::black_box(s.totals(now - 365 * DAY, now).unwrap())
    });
    time("bests week", &|| {
        std::hint::black_box(s.bests(now - 7 * DAY, now).unwrap())
    });
    time("bests all", &|| {
        std::hint::black_box(s.bests(0, now).unwrap())
    });
    time("stuck", &|| {
        std::hint::black_box(s.stuck("squat", now).unwrap())
    });
    time("next_weight", &|| {
        std::hint::black_box(s.next_weight("press").unwrap())
    });
    time("rest_taken", &|| {
        std::hint::black_box(s.rest_taken("squat").unwrap())
    });
    time("rests_of", &|| {
        std::hint::black_box(s.rests_of(last).unwrap())
    });
    let _ = std::fs::remove_file(&path);
}
