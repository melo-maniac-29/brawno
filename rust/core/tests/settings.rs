//! Settings saved by an earlier version keep what they had, also a choice that is gone since.
use fit_core::*;

#[test]
fn fields_added_later_start_at_their_defaults() {
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("data.db");
    let path = path.to_str().unwrap();
    drop(Store::open(path).unwrap());
    rusqlite::Connection::open(path)
        .unwrap()
        .execute(
            "INSERT INTO settings (id, data) VALUES (1, ?1)",
            [
                r#"{"theme":"Dark","pounds":true,"miles":false,"rest_s":60,"keep_awake":true,
                 "female_body":false,"welcomed":true,"pointed_out":true}"#,
            ],
        )
        .unwrap();

    let saved = Store::open(path).unwrap().settings().unwrap();
    assert_eq!((saved.theme, saved.rest_s), (Theme::Dark, 60));
    assert!(!saved.no_alerts);
    assert_eq!(saved.bar_grams, None);
}
