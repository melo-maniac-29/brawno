//! The first time in the app: whether it is over, and the units it starts with.
mod common;
use common::*;
use fit_core::*;

fn welcomed(s: &Store) -> bool {
    s.settings().unwrap().welcomed
}

#[test]
fn saving_or_keeping_a_routine_or_starting_a_workout_ends_the_welcome() {
    let mut s = store();
    assert!(!welcomed(&s));
    upper(&mut s);
    assert!(welcomed(&s));

    let mut s = store();
    s.keep_routine(routine("A", vec![])).unwrap();
    assert!(welcomed(&s));

    let mut s = store();
    s.start_workout(None, 1).unwrap();
    assert!(welcomed(&s));
}

#[test]
fn a_refused_save_leaves_the_welcome() {
    let mut s = store();
    assert!(s.save_routine(routine(" ", vec![])).is_err());
    assert!(s.keep_routine(routine(" ", vec![])).is_err());
    assert!(s.start_workout(Some(7), 1).is_err());
    assert!(!welcomed(&s));
}

#[test]
fn deleting_every_routine_does_not_bring_the_welcome_back() {
    let mut s = store();
    let id = upper(&mut s);
    s.delete_routine(id).unwrap();
    assert!(welcomed(&s));
}

#[test]
fn the_first_units_are_set_once_and_never_change_a_choice() {
    let mut s = store();
    let first = s.first_settings(true, true).unwrap();
    assert_eq!(
        first,
        Settings {
            pounds: true,
            miles: true,
            ..Default::default()
        }
    );
    s.save_settings(Settings {
        pounds: false,
        ..first
    })
    .unwrap();
    let later = s.first_settings(true, true).unwrap();
    assert!(!later.pounds && later.miles && !later.welcomed);
}
