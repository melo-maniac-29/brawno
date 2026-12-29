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
    let plan = s.read_plan(&read("plans/gym-6.json")).unwrap();
    let ids = s.save_plan(plan.routines).unwrap();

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
    drop(s);
    let db = rusqlite::Connection::open(&path).unwrap();
    db.execute_batch(&copies(&db, 520)).unwrap();
    drop(db);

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
    time("next routine", &mut || {
        s.next_routine().unwrap();
    });
    time("last done", &mut || {
        assert_eq!(s.last_done().unwrap().len(), 6)
    });
    time("library", &mut || {
        assert_eq!(s.exercises("", None).unwrap().len(), 680)
    });
    time("exercise history", &mut || {
        assert!(!s
            .exercise_history("lat-pulldown", None, 20)
            .unwrap()
            .is_empty())
    });
    time("start", &mut || {
        s.start_workout(Some(ids[0]), now).unwrap();
    });
    let set = s.active_workout().unwrap().unwrap().exercises[0].sets[0].id;
    time("complete a set", &mut || {
        s.complete_set(set, now + 1).unwrap();
    });
    println!("{slow:#?}");
    for (name, took) in slow {
        // Phones are several times slower than this machine, so the limit is far below "noticeable".
        assert!(took < Duration::from_millis(400), "{name} took {took:?}");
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
