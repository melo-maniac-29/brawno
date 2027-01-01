//! The first time an exercise is done: after its first set the person says how it felt, and the
//! sets still to come go one step up or down.
mod common;
use common::*;
use fit_core::*;

fn reps(n: i64) -> Values {
    Values {
        reps: Some(n),
        ..Default::default()
    }
}

/// Three sets of press and of the weighted dip, no weights planned. Returns the running workout.
fn started(s: &mut Store) -> Workout {
    let sets = vec![plan(reps(10)); 3];
    let r = s
        .save_routine(routine(
            "A",
            vec![item("press", sets.clone()), item("dip", sets)],
        ))
        .unwrap();
    s.start_workout(Some(r), 100).unwrap()
}

/// Does the first set of the exercise at `at` with this weight.
fn first_set(s: &mut Store, w: &Workout, at: usize, grams: i64) -> Workout {
    let set = w.exercises[at].sets[0].id;
    let values = Values {
        weight_grams: Some(grams),
        reps: Some(10),
        ..Default::default()
    };
    s.set_values(set, values).unwrap();
    s.complete_set(set, 200).unwrap()
}

fn weights(w: &Workout, at: usize) -> Vec<Option<i64>> {
    let sets = w.exercises[at].sets.iter();
    sets.map(|s| s.values.weight_grams).collect()
}

#[test]
fn it_is_asked_only_between_the_first_set_and_the_second() {
    let mut s = store();
    let w = started(&mut s);
    assert!(!w.exercises[0].ask_feel, "nothing is done yet");
    let w = first_set(&mut s, &w, 0, 20_000);
    assert!(w.exercises[0].ask_feel);
    assert!(!w.exercises[1].ask_feel, "each exercise for itself");
    let w = s.complete_set(w.exercises[0].sets[1].id, 300).unwrap();
    assert!(!w.exercises[0].ask_feel, "the second set is done");
}

#[test]
fn too_light_and_too_heavy_move_the_sets_to_come_by_one_step() {
    let mut s = store();
    let w = started(&mut s);
    let w = first_set(&mut s, &w, 0, 20_000);
    let row = w.exercises[0].id;
    let w = s.first_feel(row, Feel::TooLight).unwrap();
    assert_eq!(weights(&w, 0), [Some(20_000), Some(22_500), Some(22_500)]);
    // Said again, or changed: always from the set that was done, never twice.
    let w = s.first_feel(row, Feel::TooLight).unwrap();
    assert_eq!(weights(&w, 0), [Some(20_000), Some(22_500), Some(22_500)]);
    let w = s.first_feel(row, Feel::TooHeavy).unwrap();
    assert_eq!(weights(&w, 0), [Some(20_000), Some(17_500), Some(17_500)]);
    let w = s.first_feel(row, Feel::AboutRight).unwrap();
    assert_eq!(weights(&w, 0), [Some(20_000), Some(20_000), Some(20_000)]);
}

#[test]
fn the_step_is_the_one_chosen_for_the_exercise() {
    let mut s = store();
    let mut settings = s.settings().unwrap();
    settings.weight_steps.insert("press".into(), 5000);
    s.save_settings(settings).unwrap();
    let w = started(&mut s);
    let w = first_set(&mut s, &w, 0, 20_000);
    let w = s.first_feel(w.exercises[0].id, Feel::TooLight).unwrap();
    assert_eq!(weights(&w, 0)[1], Some(25_000));
    // A step down that would leave nothing leaves the weight.
    let w = first_set(&mut s, &w, 1, 3000);
    let mut settings = s.settings().unwrap();
    settings.weight_steps.insert("dip".into(), 5000);
    s.save_settings(settings).unwrap();
    let w = s.first_feel(w.exercises[1].id, Feel::TooHeavy).unwrap();
    assert_eq!(weights(&w, 1)[1], Some(3000));
}

#[test]
fn someone_who_says_nothing_gets_the_weight_they_used() {
    let mut s = store();
    let w = started(&mut s);
    let w = first_set(&mut s, &w, 0, 20_000);
    assert_eq!(weights(&w, 0), [Some(20_000); 3]);
}

#[test]
fn it_is_not_asked_where_there_is_no_weight() {
    let mut s = store();
    let plank = plan(Values {
        duration_s: Some(30),
        ..Default::default()
    });
    let r = s
        .save_routine(routine("P", vec![item("plank", vec![plank; 2])]))
        .unwrap();
    let w = s.start_workout(Some(r), 100).unwrap();
    let w = s.complete_set(w.exercises[0].sets[0].id, 150).unwrap();
    assert!(!w.exercises[0].ask_feel);
}

#[test]
fn it_is_not_asked_once_there_is_a_last_time() {
    let mut s = store();
    let w = started(&mut s);
    first_set(&mut s, &w, 0, 20_000);
    s.finish_workout("A".into(), String::new(), 400, false)
        .unwrap();
    let r = s.routines().unwrap()[0].id;
    let w = s.start_workout(Some(r), 1000).unwrap();
    let w = s.complete_set(w.exercises[0].sets[0].id, 1100).unwrap();
    assert!(!w.exercises[0].ask_feel);
    // And saying it anyway changes nothing.
    let before = weights(&w, 0);
    let w = s.first_feel(w.exercises[0].id, Feel::TooLight).unwrap();
    assert_eq!(weights(&w, 0), before);
}
