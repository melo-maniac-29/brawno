mod common;
use fit_core::Store;
use rusqlite::Connection;

fn version(path: &str) -> i64 {
    Connection::open(path)
        .unwrap()
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap()
}

#[test]
fn new_file_gets_latest_version() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("a.db");
    let path = path.to_str().unwrap();
    drop(Store::open(path).unwrap());
    assert!(version(path) >= 1);
}

#[test]
fn reopening_keeps_data() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("a.db");
    let path = path.to_str().unwrap();
    Store::open(path)
        .unwrap()
        .start_workout(None, 1_000)
        .unwrap();
    let again = Store::open(path)
        .unwrap()
        .active_workout()
        .unwrap()
        .unwrap();
    assert_eq!(again.started_ms, 1_000);
}

#[test]
fn newer_database_is_refused() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("a.db");
    let path = path.to_str().unwrap();
    let db = Connection::open(path).unwrap();
    db.execute_batch(
        "CREATE TABLE keep (x); INSERT INTO keep VALUES (7); PRAGMA user_version = 999;",
    )
    .unwrap();
    drop(db);
    assert!(Store::open(path).is_err());
    assert_eq!(version(path), 999);
    let kept: i64 = Connection::open(path)
        .unwrap()
        .query_row("SELECT x FROM keep", [], |r| r.get(0))
        .unwrap();
    assert_eq!(kept, 7);
}

#[test]
fn failed_migration_leaves_old_version() {
    let mut db = Connection::open_in_memory().unwrap();
    fit_core::db::migrate(&mut db, &["CREATE TABLE a (x);"]).unwrap();
    let broken = [
        "CREATE TABLE a (x);",
        "CREATE TABLE b (x); THIS IS NOT SQL;",
    ];
    assert!(fit_core::db::migrate(&mut db, &broken).is_err());
    let v: i64 = db
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap();
    assert_eq!(v, 1);
    assert!(db.prepare("SELECT * FROM b").is_err());
}

#[test]
fn everything_has_a_name_that_is_unique_everywhere_and_never_changes() {
    let folder = tempfile::tempdir().unwrap();
    let uids = |file: &str, table: &str| -> Vec<String> {
        let db = rusqlite::Connection::open(folder.path().join(file)).unwrap();
        let mut all = db
            .prepare(&format!("SELECT uid FROM {table} ORDER BY rowid"))
            .unwrap();
        let found = all.query_map([], |r| r.get(0)).unwrap();
        found.map(|uid| uid.unwrap()).collect()
    };
    let fill = |file: &str| -> Store {
        let path = folder.path().join(file);
        let mut s = Store::open(path.to_str().unwrap()).unwrap();
        s.sync_catalog(common::CATALOG, common::KINDS, common::COMMON)
            .unwrap();
        let routine = common::upper(&mut s);
        s.start_workout(Some(routine), 1).unwrap();
        common::finish_all(&mut s, 100);
        s
    };
    let (mut one, _two) = (fill("one.db"), fill("two.db"));
    for table in ["routines", "workouts"] {
        // The same id on both phones, but not the same thing.
        assert_ne!(uids("one.db", table), uids("two.db", table));
    }
    let before = (uids("one.db", "routines"), uids("one.db", "workouts"));
    let mut routine = one.routines().unwrap().remove(0);
    routine.name = "Changed".into();
    one.save_routine(routine).unwrap();
    let mut workout = one.workout(1).unwrap();
    workout.notes = "Changed".into();
    one.edit_workout(workout).unwrap();
    assert_eq!(
        before,
        (uids("one.db", "routines"), uids("one.db", "workouts"))
    );
}
