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
