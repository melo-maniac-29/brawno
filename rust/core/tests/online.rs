//! What the app keeps for its online part: changes waiting to be sent, and what was published.
mod common;

use common::store;
use fit_core::{Kind, NewExercise, Outgoing, Routine, Store, Week};

fn change(account: &str, path: &str) -> Outgoing {
    Outgoing {
        account: account.into(),
        method: "PUT".into(),
        path: path.into(),
        body: "{}".into(),
        label: format!("Change {path}"),
        ..Default::default()
    }
}

fn paths(store: &Store, account: &str) -> Vec<String> {
    store
        .outbox(account)
        .unwrap()
        .into_iter()
        .map(|c| c.path)
        .collect()
}

#[test]
fn changes_wait_in_the_order_they_were_made_each_with_its_own_write_id() {
    let mut store = store();
    let first = store.outbox_add(change("a", "/one")).unwrap();
    let second = store.outbox_add(change("a", "/two")).unwrap();
    store.outbox_add(change("b", "/theirs")).unwrap();
    assert_eq!(paths(&store, "a"), ["/one", "/two"]);
    assert_eq!(first.write_id.len(), 32);
    assert!(first.write_id.bytes().all(|b| b.is_ascii_hexdigit()));
    assert_ne!(first.write_id, second.write_id);
    assert_eq!((first.attempts, first.failed), (0, None));

    store.outbox_attempt(first.id).unwrap();
    store
        .outbox_fail(second.id, "There is nothing here")
        .unwrap();
    let kept = store.outbox("a").unwrap();
    assert_eq!((kept[0].attempts, &kept[0].write_id), (1, &first.write_id));
    assert_eq!(kept[1].failed.as_deref(), Some("There is nothing here"));
    store.outbox_remove(first.id).unwrap();
    assert_eq!(paths(&store, "a"), ["/two"]);
    store.outbox_clear().unwrap();
    assert!(paths(&store, "a").is_empty() && paths(&store, "b").is_empty());
}

#[test]
fn a_routine_or_week_keeps_its_published_id_until_it_is_taken_down() {
    let mut store = store();
    let routine = store
        .save_routine(Routine {
            id: 0,
            name: "Push".into(),
            exercises: vec![],
        })
        .unwrap();
    let week = store
        .save_week(
            Week {
                id: 0,
                name: "Mine".into(),
                days: vec![Some(routine), None, None, None, None, None, None],
                active: false,
            },
            "2026-12-28".into(),
        )
        .unwrap();
    assert_eq!(store.published("a", false, routine).unwrap(), None);
    let id = store.publish_id("a", false, routine).unwrap();
    assert_eq!(id.len(), 32);
    assert_eq!(store.publish_id("a", false, routine).unwrap(), id);
    assert_eq!(
        store.published("a", false, routine).unwrap(),
        Some(id.clone())
    );
    // A week of the same number is another thing, and another account publishes its own.
    assert_ne!(store.publish_id("a", true, week).unwrap(), id);
    assert_ne!(store.publish_id("b", false, routine).unwrap(), id);
    // Once taken down the id is never used again: publishing anew gets another.
    store.unpublished(&id).unwrap();
    assert_eq!(store.published("a", false, routine).unwrap(), None);
    assert_ne!(store.publish_id("a", false, routine).unwrap(), id);
    assert!(store.publish_id("a", false, 999).is_err());
}

#[test]
fn a_counted_plan_is_remembered_for_each_account() {
    let mut store = store();
    assert!(!store.counted("a", "p").unwrap());
    store.set_counted("a", "p", true).unwrap();
    store.set_counted("a", "p", true).unwrap();
    assert!(store.counted("a", "p").unwrap());
    assert!(!store.counted("b", "p").unwrap());
    store.set_counted("a", "p", false).unwrap();
    assert!(!store.counted("a", "p").unwrap());
}

#[test]
fn nothing_of_the_online_part_is_in_a_backup() {
    let mut store = store();
    store
        .create_exercise(NewExercise {
            name: "Towel press".into(),
            kind: Kind::WeightReps,
            muscle: "Chest".into(),
            clip_id: None,
        })
        .unwrap();
    store
        .outbox_add(change("quokka-account", "/quokka-path"))
        .unwrap();
    store
        .set_counted("quokka-account", "quokka-plan", true)
        .unwrap();
    assert!(!store.write_backup(0).unwrap().contains("quokka"));
}
