//! Ten years of training six days a week: nothing the user waits for may get slow.
use fit_core::*;
use std::time::{Duration, Instant};

const DAY: i64 = 86_400_000;

#[test]
fn ten_years_of_training_stay_fast() {
    let root = concat!(env!("CARGO_MANIFEST_DIR"), "/../../assets");
    let read = |p: &str| std::fs::read_to_string(format!("{root}/{p}")).unwrap();
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("data.db");
    let mut s = Store::open(path.to_str().unwrap()).unwrap();
    s.sync_catalog(
        &read("catalog.json"),
        &read("kinds.json"),
        &read("common.json"),
    )
    .unwrap();
    let plan = s
        .read_plan(&read("plans/gym-6-01-push-pull-legs.json"))
        .unwrap();
    let ids: Vec<i64> = plan
        .routines
        .into_iter()
        .map(|r| s.save_routine(r).unwrap())
        .collect();

    // One real workout of each routine, copied in bulk: doing 3,120 by hand would test the disk.
    for (i, id) in ids.iter().enumerate() {
        let start = i as i64 * DAY;
        let w = s.start_workout(Some(*id), start).unwrap();
        for e in &w.exercises {
            for set in &e.sets {
                s.complete_set(set.id, start + 1000).unwrap();
            }
        }
        s.finish_workout("Day".into(), String::new(), start + 3_600_000, false)
            .unwrap();
    }
    let days = (0..7).map(|d| ids.get(d).copied()).collect();
    let week = Week {
        id: 0,
        name: "Six days".into(),
        days,
        active: false,
    };
    let week = s.save_week(week, "2026-12-28".into()).unwrap();
    s.use_week(week, "2026-12-28".into()).unwrap();
    drop(s);
    let db = rusqlite::Connection::open(&path).unwrap();
    db.execute_batch(&copies(&db, 520)).unwrap();
    // Weights that vary, so records have something to work on, and a weigh-in every day.
    db.execute_batch(
        "UPDATE workout_sets SET weight_grams = 20000 + id % 997 * 100;
         WITH RECURSIVE d(d) AS (SELECT 0 UNION ALL SELECT d + 1 FROM d WHERE d < 3649)
         INSERT INTO body_weights (grams, at_ms) SELECT 80000, d * 86400000 FROM d;",
    )
    .unwrap();
    drop(db);
    // The app waits for the disk with each write. Without this the first one would also wait for the
    // ten years written just now, which nobody's phone does.
    std::fs::OpenOptions::new()
        .write(true)
        .open(&path)
        .and_then(|f| f.sync_all())
        .unwrap();

    let opened = Instant::now();
    let mut s = Store::open(path.to_str().unwrap()).unwrap();
    s.sync_catalog(
        &read("catalog.json"),
        &read("kinds.json"),
        &read("common.json"),
    )
    .unwrap();
    let mut slow = vec![("open", opened.elapsed())];
    let mut time = |name, call: &mut dyn FnMut()| {
        let from = Instant::now();
        call();
        slow.push((name, from.elapsed()));
    };
    let now = 4000 * DAY;
    time("first page", &mut || {
        assert_eq!(s.workouts(None, 20).unwrap().len(), 20)
    });
    time("month", &mut || {
        s.workouts_between(1000 * DAY, 1042 * DAY).unwrap();
    });
    // What Today asks for on a week with a workout on every day.
    let starts: Vec<i64> = (0..8).map(|d| (3000 + d) * DAY).collect();
    let dates: Vec<String> = (1..=7).map(|d| format!("2030-01-0{d}")).collect();
    let next_dates: Vec<String> = (8..=14).map(|d| format!("2030-01-{d:02}")).collect();
    time("today", &mut || {
        let o = s
            .week_overview(starts.clone(), dates.clone(), next_dates.clone(), 6)
            .unwrap();
        assert!(o.done.len() >= 5, "{}", o.done.len());
        assert_eq!(o.routines.len(), 6);
    });
    time("library", &mut || {
        assert_eq!(s.exercises("", None).unwrap().len(), 695)
    });
    time("exercise history", &mut || {
        assert!(!s
            .exercise_history("neutral-grip-lat-pulldown", None, 20)
            .unwrap()
            .is_empty())
    });
    time("records", &mut || {
        assert!(!s
            .exercise_records("neutral-grip-lat-pulldown")
            .unwrap()
            .is_empty())
    });
    time("progress", &mut || {
        assert!(
            s.exercise_progress("neutral-grip-lat-pulldown", 0)
                .unwrap()
                .len()
                >= 520
        )
    });
    time("most done", &mut || {
        assert_eq!(s.most_done(0, 3).unwrap().len(), 3)
    });
    time("muscle sets, a week", &mut || {
        assert!(!s.muscle_sets(3000 * DAY, 3007 * DAY).unwrap().is_empty())
    });
    time("body weight", &mut || {
        assert_eq!(s.body_weights(0, now).unwrap().len(), 3650)
    });
    time("past workout", &mut || {
        let id = s.workouts(None, 1).unwrap()[0].id;
        s.workout(id).unwrap();
    });
    time("start", &mut || {
        s.start_workout(Some(ids[0]), now).unwrap();
    });
    let set = s.active_workout().unwrap().unwrap().exercises[0].sets[0].id;
    time("complete a set", &mut || {
        s.complete_set(set, now + 1).unwrap();
    });
    // With something done in every exercise, each one's whole history is read for its records.
    let workout = s.active_workout().unwrap().unwrap();
    for e in &workout.exercises {
        s.complete_set(e.sets[0].id, now + 2).unwrap();
    }
    // A stretch has a single set, so the last exercise with a second one.
    let last = workout.exercises.iter().rev().find(|e| e.sets.len() > 1);
    let last = last.unwrap().sets[1].id;
    let mut time = |name, call: &mut dyn FnMut()| {
        let from = Instant::now();
        call();
        slow.push((name, from.elapsed()));
    };
    time("complete a set, all exercises begun", &mut || {
        s.complete_set(last, now + 3).unwrap();
    });
    s.discard_workout().unwrap();

    let mut heavy = Vec::new();
    let mut time = |name, call: &mut dyn FnMut()| {
        let from = Instant::now();
        call();
        heavy.push((name, from.elapsed()));
    };
    let mut backup = String::new();
    time("back up", &mut || backup = s.write_backup(now).unwrap());
    time("look at backup", &mut || {
        assert_eq!(s.look_at_backup(&backup).unwrap().workouts, 3126)
    });
    time("restore", &mut || s.restore_backup(&backup).unwrap());
    time("csv", &mut || {
        assert!(s.write_csv().unwrap().len() > 1_000_000)
    });
    assert_eq!(s.write_backup(now).unwrap(), backup);

    println!("{slow:#?}\n{heavy:#?}\nbackup: {} bytes", backup.len());
    for (name, took) in slow {
        // Phones are several times slower than this machine, so the limit is far below "noticeable".
        assert!(took < Duration::from_millis(400), "{name} took {took:?}");
    }
    // A few seconds in a release build; a debug build is only kept from growing out of hand.
    let limit = Duration::from_secs(if cfg!(debug_assertions) { 30 } else { 5 });
    for (name, took) in heavy {
        assert!(took < limit, "{name} took {took:?}");
    }
}

/// SQL that repeats every finished workout `times` times, six days later each time.
fn copies(db: &rusqlite::Connection, times: i64) -> String {
    let columns = |table: &str, skip: &[&str]| -> Vec<String> {
        db.prepare(&format!("PRAGMA table_info({table})"))
            .unwrap()
            .query_map([], |r| r.get::<_, String>(1))
            .unwrap()
            .map(|c| c.unwrap())
            .filter(|c| !skip.contains(&c.as_str()))
            .collect()
    };
    let step = 100_000; // ids of copy k are shifted by k * step
    let mut sql = format!(
        "BEGIN; CREATE TEMP TABLE k AS WITH RECURSIVE c(k) AS (SELECT 1 UNION ALL SELECT k + 1 FROM c WHERE k < {times}) SELECT k FROM c;"
    );
    for (table, keys) in [
        ("workouts", vec!["id"]),
        ("workout_exercises", vec!["id", "workout_id"]),
        ("workout_sets", vec!["id", "workout_exercise_id"]),
    ] {
        let rest = columns(table, &[&keys[..], &["uid"]].concat());
        let names: Vec<String> = keys
            .iter()
            .map(|c| c.to_string())
            .chain(rest.clone())
            .collect();
        let values: Vec<String> = keys
            .iter()
            .map(|c| format!("t.{c} + k * {step}"))
            .chain(rest.iter().map(|c| {
                if c == "started_ms" || c == "ended_ms" {
                    format!("t.{c} + k * {}", 6 * DAY)
                } else {
                    format!("t.{c}")
                }
            }))
            .collect();
        sql += &format!(
            "INSERT INTO {table} ({}) SELECT {} FROM {table} t, k;",
            names.join(","),
            values.join(",")
        );
    }
    sql + "COMMIT;"
}
