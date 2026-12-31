//! Who a workout was trained with.
mod common;
use common::*;
use fit_core::*;
use serde_json::{json, Value};

fn person(letter: char, name: &str) -> WorkoutPerson {
    WorkoutPerson {
        account: letter.to_string().repeat(32),
        name: name.into(),
    }
}

/// A finished workout that ended at `end`, with these people.
fn trained(s: &mut Store, end: i64, with: &[WorkoutPerson]) -> i64 {
    s.start_workout(None, end - 100).unwrap();
    s.add_exercises(vec!["press".into()]).unwrap();
    let id = s.active_workout().unwrap().unwrap().id;
    s.set_workout_people(id, with).unwrap();
    for set in &s.active_workout().unwrap().unwrap().exercises[0].sets {
        s.set_values(set.id, kg(20, 8)).unwrap();
    }
    finish_all(s, end)
}

#[test]
fn people_are_kept_in_their_order_replaced_and_gone_with_the_workout() {
    let mut s = store();
    let both = [person('b', "Vishnu"), person('a', "Anu")];
    let id = trained(&mut s, 1000, &both);
    assert_eq!(s.workout_people(id).unwrap(), both);
    s.set_workout_people(id, &both[1..]).unwrap();
    assert_eq!(s.workout_people(id).unwrap(), both[1..]);
    s.delete_workout(id).unwrap();
    assert!(s.workout_people(id).unwrap().is_empty());
    // A workout that is gone takes nobody.
    assert!(s.set_workout_people(id, &both).is_err());

    s.start_workout(None, 2000).unwrap();
    let running = s.active_workout().unwrap().unwrap().id;
    s.set_workout_people(running, &both).unwrap();
    s.discard_workout().unwrap();
    assert!(s.workout_people(running).unwrap().is_empty());
}

#[test]
fn who_was_trained_with_most_is_counted_over_finished_workouts() {
    let mut s = store();
    let (anu, vishnu) = (person('a', "Anu"), person('b', "Vishnu"));
    trained(&mut s, 1000, std::slice::from_ref(&anu));
    trained(&mut s, 2000, &[vishnu.clone(), person('a', "Anu K")]);
    trained(&mut s, 9000, std::slice::from_ref(&vishnu));
    let found = s.people_between(0, 5000).unwrap();
    // The newest name, and whoever was there most often first.
    assert_eq!(found, [person('a', "Anu K"), vishnu.clone()]);
    assert_eq!(s.people_between(5000, 10_000).unwrap(), [vishnu]);
}

#[test]
fn a_backup_holds_them_and_one_without_them_is_as_before() {
    let mut s = store();
    trained(&mut s, 1000, &[]);
    let without: Value = serde_json::from_str(&s.write_backup(1).unwrap()).unwrap();
    assert_eq!(without["format"], 1);
    assert!(without["workouts"][0].get("with").is_none());

    trained(&mut s, 2000, &[person('a', "Anu")]);
    let file = s.write_backup(1).unwrap();
    let held: Value = serde_json::from_str(&file).unwrap();
    // An app from before would drop the names without a word.
    assert_eq!(held["format"], 3);
    assert_eq!(
        held["workouts"][1]["with"],
        json!([{"account": "a".repeat(32), "name": "Anu"}])
    );

    let mut other = store();
    other.restore_backup(&file).unwrap();
    let restored = other.workouts(None, 10).unwrap()[0].id;
    assert_eq!(
        other.workout_people(restored).unwrap(),
        [person('a', "Anu")]
    );
    assert_eq!(other.write_backup(1).unwrap(), file);

    // An older file has none, and leaves none behind.
    other.restore_backup(&without.to_string()).unwrap();
    assert!(other.people_between(0, 5000).unwrap().is_empty());
}

#[test]
fn a_file_with_nameless_or_double_people_is_refused() {
    let mut s = store();
    trained(&mut s, 1000, &[person('a', "Anu")]);
    let file: Value = serde_json::from_str(&s.write_backup(1).unwrap()).unwrap();
    let anu = file["workouts"][0]["with"][0].clone();
    for wrong in [
        json!([{"account": "a", "name": " "}]),
        json!([{"account": "", "name": "Anu"}]),
        json!([anu, anu]),
    ] {
        let mut changed = file.clone();
        changed["workouts"][0]["with"] = wrong.clone();
        assert!(s.restore_backup(&changed.to_string()).is_err(), "{wrong}");
    }
}
