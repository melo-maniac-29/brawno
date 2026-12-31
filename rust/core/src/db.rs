//! The database file: opening, schema versions and JSON columns.
use anyhow::{ensure, Context};
use rusqlite::Connection;
use serde::{de::DeserializeOwned, Serialize};

use crate::Result;

/// Entry n takes the database from version n to n + 1. Never edit a released entry.
///
/// `id` counts up on this phone only. `uid` is the same thing's name everywhere, for backups, other
/// phones and sharing; it never changes and is never reused.
const MIGRATIONS: &[&str] = &[
    "
CREATE TABLE exercises (
    n INTEGER PRIMARY KEY AUTOINCREMENT,
    uid TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    id TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    kind TEXT NOT NULL,
    muscle_group TEXT,
    muscles TEXT NOT NULL,
    mistakes TEXT NOT NULL,
    clip_id TEXT,
    common INTEGER,
    custom INTEGER NOT NULL,
    hidden INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE routines (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    uid TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    position INTEGER NOT NULL,
    data TEXT NOT NULL
);
CREATE TABLE workouts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    uid TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    routine_id INTEGER,
    plan TEXT,
    name TEXT NOT NULL,
    notes TEXT NOT NULL,
    started_ms INTEGER NOT NULL,
    ended_ms INTEGER,
    current_set INTEGER,
    rest TEXT
);
CREATE UNIQUE INDEX one_active_workout ON workouts (ifnull(ended_ms, 0)) WHERE ended_ms IS NULL;
CREATE INDEX workouts_by_start ON workouts (started_ms);
CREATE INDEX workouts_by_routine ON workouts (routine_id, started_ms, ended_ms);
CREATE TABLE workout_exercises (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    workout_id INTEGER NOT NULL REFERENCES workouts (id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    slot INTEGER NOT NULL,
    exercise_id TEXT NOT NULL REFERENCES exercises (id),
    planned_exercise_id TEXT NOT NULL,
    plan_index INTEGER,
    notes TEXT NOT NULL,
    alternatives TEXT NOT NULL
);
CREATE INDEX workout_exercises_by_workout ON workout_exercises (workout_id);
CREATE INDEX workout_exercises_by_exercise ON workout_exercises (exercise_id, workout_id);
CREATE TABLE workout_sets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    workout_exercise_id INTEGER NOT NULL REFERENCES workout_exercises (id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    set_type TEXT NOT NULL,
    weight_grams INTEGER,
    reps INTEGER,
    duration_s INTEGER,
    distance_m INTEGER,
    rest_s INTEGER NOT NULL,
    done_at_ms INTEGER,
    plan_set INTEGER
);
CREATE INDEX workout_sets_by_exercise ON workout_sets (workout_exercise_id);
CREATE TABLE settings (id INTEGER PRIMARY KEY CHECK (id = 1), data TEXT NOT NULL);
",
    "
CREATE TABLE body_weights (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    uid TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    grams INTEGER NOT NULL,
    at_ms INTEGER NOT NULL
);
CREATE INDEX body_weights_by_time ON body_weights (at_ms);
",
    "ALTER TABLE exercises ADD COLUMN equipment TEXT NOT NULL DEFAULT '[]';",
    // A week is active from a local date on, and the index allows one. A day without a row is rest,
    // so deleting a routine turns its days into rest.
    "
CREATE TABLE weeks (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    uid TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    name TEXT NOT NULL,
    active_since TEXT
);
CREATE UNIQUE INDEX one_active_week ON weeks ((active_since IS NOT NULL))
    WHERE active_since IS NOT NULL;
CREATE TABLE week_days (
    week_id INTEGER NOT NULL REFERENCES weeks (id) ON DELETE CASCADE,
    day INTEGER NOT NULL CHECK (day BETWEEN 0 AND 6),
    routine_id INTEGER NOT NULL REFERENCES routines (id) ON DELETE CASCADE,
    PRIMARY KEY (week_id, day)
);
CREATE INDEX week_days_by_routine ON week_days (routine_id);
CREATE TABLE day_changes (
    date TEXT PRIMARY KEY,
    routine_id INTEGER REFERENCES routines (id) ON DELETE SET NULL
);
CREATE INDEX day_changes_by_routine ON day_changes (routine_id);
",
    // The online part: changes waiting to be sent, the plan each shared routine or week became,
    // and the plans a person was counted on. None of it goes into backups.
    "
CREATE TABLE outbox (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    write_id TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    account TEXT NOT NULL,
    method TEXT NOT NULL,
    path TEXT NOT NULL,
    body TEXT NOT NULL,
    label TEXT NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    failed TEXT
);
CREATE TABLE published (
    account TEXT NOT NULL,
    week INTEGER NOT NULL,
    uid TEXT NOT NULL,
    plan_id TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    PRIMARY KEY (account, week, uid)
);
CREATE TABLE counted (account TEXT NOT NULL, plan_id TEXT NOT NULL, PRIMARY KEY (account, plan_id));
",
    // Warm up, workout and stretch. The part is written as `Part` is in JSON.
    "
ALTER TABLE workout_exercises ADD COLUMN section TEXT NOT NULL DEFAULT '\"Workout\"';
ALTER TABLE workout_exercises ADD COLUMN skipped INTEGER NOT NULL DEFAULT 0;
",
    // The client's side of personal training: who the trainer is, what was last agreed for the week
    // and each changed date, and what was sent. None of it goes into backups.
    "
CREATE TABLE coach (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    account TEXT NOT NULL,
    relation TEXT NOT NULL,
    trainer TEXT NOT NULL,
    seq INTEGER NOT NULL DEFAULT 0,
    -- What the service's clock is ahead of the phone's, as last heard.
    shift INTEGER NOT NULL DEFAULT 0,
    -- The latest time a request was sent with: the next one is later, whatever the clock says.
    sent INTEGER NOT NULL DEFAULT 0
);
-- The body weights the trainer has, so that each is sent once.
CREATE TABLE coach_weights (at_ms INTEGER PRIMARY KEY, grams INTEGER NOT NULL);
CREATE TABLE coach_slots (
    key TEXT PRIMARY KEY,
    version INTEGER NOT NULL DEFAULT 0,
    agreed TEXT,
    server TEXT,
    theirs TEXT,
    change_id TEXT,
    change_value TEXT,
    seen INTEGER NOT NULL DEFAULT 0,
    -- The trainer's plan here needs a newer app.
    unread INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE coach_sent (
    uid TEXT PRIMARY KEY,
    started_ms INTEGER NOT NULL,
    ended_ms INTEGER NOT NULL,
    date TEXT NOT NULL,
    digest INTEGER NOT NULL
);
CREATE TABLE coach_asks (key TEXT PRIMARY KEY, ask INTEGER NOT NULL, version INTEGER NOT NULL);
",
    // What the app itself put on a date, as when a first week begins with its first workout. A date
    // that still holds it is not a change somebody made, and undoing one goes back to it.
    "
ALTER TABLE day_changes ADD COLUMN
    app_routine_id INTEGER REFERENCES routines (id) ON DELETE SET NULL;
",
    // Who a workout was trained with, in the order they were seen: the names stay on this phone
    // and go with the workout.
    "
CREATE TABLE workout_people (
    workout_id INTEGER NOT NULL REFERENCES workouts (id) ON DELETE CASCADE,
    account_id TEXT NOT NULL,
    name TEXT NOT NULL,
    UNIQUE (workout_id, account_id)
);
",
    // Planned workouts the account is in, each as the service last gave it. What waits to be sent
    // about one is in the outbox. Not in backups: the service has them.
    "
CREATE TABLE meets (
    account TEXT NOT NULL,
    id TEXT NOT NULL,
    meet TEXT NOT NULL,
    UNIQUE (account, id)
);
",
];

pub struct Store {
    pub(crate) db: Connection,
}

impl Store {
    pub fn open(path: &str) -> Result<Store> {
        let mut db = Connection::open(path).context("Could not open the database")?;
        // Before the pragmas: switching to WAL already writes to the file.
        check_version(&db, MIGRATIONS.len())?;
        db.execute_batch(
            "PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA synchronous = FULL;",
        )?;
        migrate(&mut db, MIGRATIONS)?;
        Ok(Store { db })
    }
}

/// Returns the schema version, refusing a file written by a newer app.
fn check_version(db: &Connection, latest: usize) -> Result<usize> {
    let version: i64 = db.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    let version = usize::try_from(version).context("The database version is not valid")?;
    ensure!(
        version <= latest,
        "This data was saved by a newer version of the app"
    );
    Ok(version)
}

/// Each step and its version bump commit together, so a failure leaves the old version.
pub fn migrate(db: &mut Connection, migrations: &[&str]) -> Result<()> {
    let version = check_version(db, migrations.len())?;
    for (i, sql) in migrations.iter().enumerate().skip(version) {
        let tx = db.transaction()?;
        tx.execute_batch(sql)?;
        tx.pragma_update(None, "user_version", i as i64 + 1)?;
        tx.commit()?;
    }
    Ok(())
}

pub(crate) fn to_json<T: Serialize>(value: &T) -> Result<String> {
    Ok(serde_json::to_string(value)?)
}

pub(crate) fn from_json<T: DeserializeOwned>(text: &str) -> Result<T> {
    serde_json::from_str(text).context("Stored data could not be read")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn version_2_keeps_custom_exercises_with_unknown_equipment() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("data.db");
        let path = path.to_str().unwrap();
        let mut db = Connection::open(path).unwrap();
        migrate(&mut db, &MIGRATIONS[..2]).unwrap();
        db.execute_batch(
            r#"INSERT INTO exercises (id, name, kind, muscles, mistakes, custom)
               VALUES ('custom:1', 'My lift', '"WeightReps"', '[]', '[]', 1);
               INSERT INTO routines (position, data) VALUES (0, '{"id":0,"name":"Mine","exercises":[
                   {"exercise_id":"custom:1","notes":"","sets":[{"set_type":"Normal",
                    "target":{"weight_grams":20000,"reps":5,"duration_s":null,"distance_m":null},
                    "rest_s":90}],"alternatives":[]}]}');
               INSERT INTO workouts (routine_id, name, notes, started_ms, ended_ms)
               VALUES (1, 'Mine', '', 1, 2);
               INSERT INTO workout_exercises
                   (workout_id, position, slot, exercise_id, planned_exercise_id, notes, alternatives)
               VALUES (1, 0, 0, 'custom:1', 'custom:1', '', '[]');
               INSERT INTO workout_sets
                   (workout_exercise_id, position, set_type, weight_grams, reps, rest_s, done_at_ms)
               VALUES (1, 0, '"Normal"', 20000, 5, 90, 2);"#,
        )
        .unwrap();
        drop(db);
        let store = Store::open(path).unwrap();
        let old = store.exercise("custom:1").unwrap();
        assert_eq!(old.name, "My lift");
        assert!(old.equipment.is_empty());
        let routine = store.routines().unwrap().remove(0);
        assert_eq!(routine.name, "Mine");
        assert_eq!(routine.exercises[0].exercise_id, "custom:1");
        assert_eq!(routine.exercises[0].sets[0].target.reps, Some(5));
        let workout = store.workout(1).unwrap();
        assert_eq!(workout.ended_ms, Some(2));
        assert_eq!(workout.exercises[0].exercise.name, "My lift");
        let set = &workout.exercises[0].sets[0];
        assert_eq!(set.values.weight_grams, Some(20000));
        assert_eq!(set.done_at_ms, Some(2));
    }

    #[test]
    fn a_version_1_file_with_data_is_upgraded_and_keeps_it() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("data.db");
        let path = path.to_str().unwrap();
        let mut db = Connection::open(path).unwrap();
        migrate(&mut db, &MIGRATIONS[..1]).unwrap();
        db.execute_batch(
            "INSERT INTO routines (position, data)
                 VALUES (0, '{\"id\":0,\"name\":\"Upper\",\"exercises\":[]}');
             INSERT INTO workouts (name, notes, started_ms, ended_ms) VALUES ('Old', '', 1, 2);
             INSERT INTO settings VALUES (1, '{\"pounds\":true}');",
        )
        .unwrap();
        drop(db);

        let mut store = Store::open(path).unwrap();
        assert_eq!(store.routines().unwrap()[0].name, "Upper");
        assert_eq!(store.workouts(None, 10).unwrap()[0].name, "Old");
        assert!(store.settings().unwrap().pounds);
        store.add_body_weight(80_000, 3).unwrap();
        assert_eq!(store.body_weights(0, 10).unwrap().len(), 1);
    }

    #[test]
    fn a_version_4_file_with_data_is_upgraded_to_have_nothing_waiting() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("data.db");
        let path = path.to_str().unwrap();
        let mut db = Connection::open(path).unwrap();
        migrate(&mut db, &MIGRATIONS[..4]).unwrap();
        db.execute_batch(
            "INSERT INTO routines (position, data)
                 VALUES (0, '{\"id\":0,\"name\":\"Upper\",\"exercises\":[]}');
             INSERT INTO weeks (name, active_since) VALUES ('Mine', '2026-12-28');",
        )
        .unwrap();
        drop(db);

        let store = Store::open(path).unwrap();
        assert_eq!(store.routines().unwrap()[0].name, "Upper");
        assert_eq!(store.weeks().unwrap()[0].name, "Mine");
        assert!(store.outbox("a").unwrap().is_empty());
        assert_eq!(store.published("a", true, 1).unwrap(), None);
    }

    #[test]
    fn a_version_3_file_with_data_is_upgraded_to_have_no_week() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("data.db");
        let path = path.to_str().unwrap();
        let mut db = Connection::open(path).unwrap();
        migrate(&mut db, &MIGRATIONS[..3]).unwrap();
        db.execute_batch(
            "INSERT INTO routines (position, data)
                 VALUES (0, '{\"id\":0,\"name\":\"Upper\",\"exercises\":[]}');
             INSERT INTO workouts (name, notes, started_ms, ended_ms) VALUES ('Old', '', 1, 2);",
        )
        .unwrap();
        drop(db);

        let mut store = Store::open(path).unwrap();
        assert_eq!(store.routines().unwrap()[0].name, "Upper");
        assert_eq!(store.workouts(None, 10).unwrap()[0].name, "Old");
        assert!(store.weeks().unwrap().is_empty());
        let week = crate::Week {
            id: 0,
            name: "Mine".into(),
            days: vec![Some(store.routines().unwrap()[0].id); 7],
            active: false,
        };
        store.save_week(week, "2026-12-29".into()).unwrap();
    }

    #[test]
    fn a_workout_from_before_parts_is_all_workout() {
        let mut db = Connection::open_in_memory().unwrap();
        migrate(&mut db, &MIGRATIONS[..5]).unwrap();
        db.execute_batch(
            "INSERT INTO exercises (id, name, kind, muscles, mistakes, custom)
                 VALUES ('press', 'Press', '\"WeightReps\"', '[]', '[]', 0);
             INSERT INTO workouts (name, notes, started_ms, ended_ms) VALUES ('A', '', 1, 2);
             INSERT INTO workout_exercises (workout_id, position, slot, exercise_id,
                 planned_exercise_id, notes, alternatives) VALUES (1, 0, 0, 'press', 'press', '', '[]');
             INSERT INTO workout_sets (workout_exercise_id, position, set_type, reps, rest_s, done_at_ms)
                 VALUES (1, 0, '\"Normal\"', 5, 90, 2);",
        )
        .unwrap();
        migrate(&mut db, MIGRATIONS).unwrap();
        let store = Store { db };
        // It did its day and its week before parts, and still does.
        assert_eq!(store.weeks_in_a_row(vec![0]).unwrap(), 1);
        let w = store.workout(1).unwrap();
        assert_eq!(
            (w.exercises[0].section, w.exercises[0].skipped),
            (crate::Section::Workout, false)
        );
    }

    #[test]
    fn a_file_of_every_older_version_is_upgraded_with_its_workout_still_running() {
        for version in 1..MIGRATIONS.len() {
            let folder = tempfile::tempdir().unwrap();
            let path = folder.path().join("data.db");
            let path = path.to_str().unwrap();
            let mut db = Connection::open(path).unwrap();
            migrate(&mut db, &MIGRATIONS[..version]).unwrap();
            db.execute_batch(
                r#"INSERT INTO exercises (id, name, kind, muscles, mistakes, custom)
                       VALUES ('press', 'Press', '"WeightReps"', '[]', '[]', 0);
                   INSERT INTO routines (position, data) VALUES (0, '{"id":0,"name":"Upper","exercises":[]}');
                   INSERT INTO workouts (name, notes, started_ms, ended_ms) VALUES ('Old', '', 1, 2);
                   INSERT INTO workouts (name, notes, started_ms) VALUES ('Now', 'mine', 10);
                   INSERT INTO workout_exercises (workout_id, position, slot, exercise_id,
                       planned_exercise_id, notes, alternatives)
                       VALUES (2, 0, 0, 'press', 'press', 'seat on 4', '[]');
                   INSERT INTO workout_sets
                       (workout_exercise_id, position, set_type, weight_grams, reps, rest_s, done_at_ms)
                       VALUES (1, 0, '"Normal"', 20000, 5, 90, 11);
                   INSERT INTO workout_sets
                       (workout_exercise_id, position, set_type, weight_grams, reps, rest_s)
                       VALUES (1, 1, '"Normal"', 22500, 5, 90);"#,
            )
            .unwrap();
            // Changed dates came with weeks, in a later version.
            let dated: bool = db
                .query_row(
                    "SELECT EXISTS (SELECT 1 FROM sqlite_master WHERE name = 'day_changes')",
                    [],
                    |r| r.get(0),
                )
                .unwrap();
            if dated {
                db.execute_batch(
                    "INSERT INTO day_changes (date, routine_id) VALUES ('2027-01-01', 1);",
                )
                .unwrap();
            }
            drop(db);

            let mut store = Store::open(path).unwrap();
            // A date changed before the app marked its own is one somebody changed.
            let friday = |store: &Store| {
                let dates = ["28", "29", "30", "31"]
                    .map(|d| format!("2026-12-{d}"))
                    .into_iter()
                    .chain(["01", "02", "03"].map(|d| format!("2027-01-{d}")))
                    .collect();
                let day = store
                    .week_view((0..8).collect(), dates, 0)
                    .unwrap()
                    .remove(4);
                (day.routine_id, day.changed)
            };
            if dated {
                assert_eq!(friday(&store), (Some(1), true), "{version}");
                store.clear_date("2027-01-01".into()).unwrap();
                assert_eq!(friday(&store), (None, false), "{version}");
            }
            let w = store.active_workout().unwrap().expect("still running");
            assert_eq!(
                (w.name.as_str(), w.notes.as_str()),
                ("Now", "mine"),
                "{version}"
            );
            let press = &w.exercises[0];
            assert_eq!(
                (press.notes.as_str(), press.section),
                ("seat on 4", crate::Section::Workout)
            );
            let done: Vec<_> = press
                .sets
                .iter()
                .map(|s| (s.values.weight_grams, s.done_at_ms))
                .collect();
            assert_eq!(
                done,
                [(Some(20000), Some(11)), (Some(22500), None)],
                "{version}"
            );
            // Nothing of coaching came of it, and the workout goes on to its end.
            assert!(store.coach_mine("a").unwrap().is_none());
            store.complete_set(press.sets[1].id, 12).unwrap();
            // Who it was trained with can be noted, and goes with the workout.
            let with = [crate::WorkoutPerson {
                account: "a".repeat(32),
                name: "Anu".into(),
            }];
            store.set_workout_people(w.id, &with).unwrap();
            store
                .finish_workout("Now".into(), String::new(), 13, false)
                .unwrap();
            assert_eq!(store.workout_people(w.id).unwrap(), with, "{version}");
            // Planned workouts can be kept, apart for each account.
            assert!(store.meets("a").unwrap().is_empty(), "{version}");
            store.meet_save("a", "1", "{}").unwrap();
            store.meet_save("a", "1", "[1]").unwrap();
            store.meet_save("b", "1", "{}").unwrap();
            assert_eq!(store.meets("a").unwrap(), ["[1]"], "{version}");
            store.meet_remove("a", "1").unwrap();
            assert!(store.meets("a").unwrap().is_empty(), "{version}");
            store.meets_clear().unwrap();
            assert!(store.meets("b").unwrap().is_empty(), "{version}");
            assert_eq!(store.workouts(None, 10).unwrap().len(), 2, "{version}");
            assert_eq!(store.routines().unwrap()[0].name, "Upper");
        }
    }
}
