//! The steps of weight: what plus, minus, "Try more" and a lighter day add or take.
mod common;
use common::*;
use fit_core::*;
use serde_json::Value;

fn grams(grams: i64, reps: i64) -> Values {
    Values {
        weight_grams: Some(grams),
        reps: Some(reps),
        ..Default::default()
    }
}

/// Steps of `grams` for the press.
fn with_step(s: &mut Store, grams: i64) {
    let mut settings = s.settings().unwrap();
    settings.weight_steps.insert("press".into(), grams);
    s.save_settings(settings).unwrap();
}

/// Three sets of 6 to 10, all done at the top with this weight.
fn topped(s: &mut Store, id: &str, weight: i64) -> i64 {
    let range = PlannedSet {
        reps_max: Some(10),
        ..plan(Values {
            reps: Some(6),
            ..Default::default()
        })
    };
    let r = s
        .save_routine(routine("A", vec![item(id, vec![range; 3])]))
        .unwrap();
    let w = s.start_workout(Some(r), 100).unwrap();
    for set in &w.exercises[0].sets {
        s.set_values(set.id, grams(weight, 10)).unwrap();
        s.complete_set(set.id, 101).unwrap();
    }
    s.finish_workout("x".into(), String::new(), 102, false)
        .unwrap();
    r
}

#[test]
fn without_a_choice_light_weights_move_by_one_and_others_by_two_and_a_half() {
    let step = |g, up| stepped_weight(g, false, None, up);
    assert_eq!((step(9000, true), step(9000, false)), (10_000, 8000));
    assert_eq!((step(10_000, true), step(10_000, false)), (12_500, 9000));
    assert_eq!((step(0, true), step(0, false)), (1000, 0));
}

#[test]
fn a_chosen_step_is_added_to_what_is_there_without_rounding() {
    let step = |g, s, up| stepped_weight(g, false, Some(s), up);
    assert_eq!(step(47_000, 7000, true), 54_000);
    assert_eq!(step(47_000, 7000, false), 40_000);
    assert_eq!(step(4500, 5000, true), 9500);
    assert_eq!(step(9500, 5000, true), 14_500);
    assert_eq!(step(3000, 5000, false), 0);
    // 100 lb and 15 lb more, shown as whole pounds.
    assert_eq!(stepped_weight(45_359, true, Some(6804), true), 52_163);
}

#[test]
fn the_offered_increase_is_the_chosen_step() {
    let mut s = store();
    let r = topped(&mut s, "press", 60_000);
    with_step(&mut s, 5000);
    assert_eq!(s.offered_weights(r, false).unwrap(), [Some(65_000)]);
    let w = s.start_workout(Some(r), 200).unwrap();
    assert_eq!(w.exercises[0].step_up.as_ref().unwrap().step_grams, 5000);
}

#[test]
fn a_lighter_day_goes_down_in_the_chosen_steps() {
    let mut s = store();
    let r = topped(&mut s, "press", 60_000);
    with_step(&mut s, 7000);
    // A tenth off 60 kg is 54: one step of 7 reaches it.
    assert_eq!(s.offered_weights(r, true).unwrap(), [Some(53_000)]);
}

#[test]
fn a_lighter_day_never_goes_below_one_step() {
    let mut s = store();
    let r = topped(&mut s, "press", 9000);
    with_step(&mut s, 7000);
    assert_eq!(s.offered_weights(r, true).unwrap(), [Some(9000)]);
}

#[test]
fn with_help_more_to_do_means_less_of_it_by_the_chosen_step() {
    let mut s = store();
    s.sync_catalog(CATALOG, r#"{"press":"BodyweightAssisted"}"#, COMMON)
        .unwrap();
    let r = topped(&mut s, "press", 30_000);
    with_step(&mut s, 7000);
    assert_eq!(s.offered_weights(r, false).unwrap(), [Some(23_000)]);
}

#[test]
fn a_choice_is_kept_until_the_unit_of_weight_changes() {
    let mut s = store();
    with_step(&mut s, 5000);
    let mut settings = s.settings().unwrap();
    settings.miles = true;
    let saved = s.save_settings(settings).unwrap();
    assert_eq!(saved.weight_steps.get("press"), Some(&5000));
    let mut settings = s.settings().unwrap();
    settings.pounds = true;
    let saved = s.save_settings(settings).unwrap();
    assert!(saved.weight_steps.is_empty());
    assert!(s.settings().unwrap().weight_steps.is_empty());
}

#[test]
fn a_backup_keeps_the_steps_and_an_old_one_has_none() {
    let mut s = store();
    let own = s
        .create_exercise(NewExercise {
            name: "Towel row".into(),
            kind: Kind::WeightReps,
            muscle: "Lats".into(),
            clip_id: None,
        })
        .unwrap();
    with_step(&mut s, 5000);
    let mut settings = s.settings().unwrap();
    settings.weight_steps.insert(own.id.clone(), 2000);
    s.save_settings(settings).unwrap();
    s.save_routine(routine("A", vec![item(&own.id, vec![plan(kg(10, 8))])]))
        .unwrap();
    let text = s.write_backup(1).unwrap();
    // Own exercises by their uid, as everywhere else in the file.
    let mut file: Value = serde_json::from_str(&text).unwrap();
    let steps = file["settings"]["weight_steps"].as_object().unwrap();
    assert!(steps.keys().any(|k| k.starts_with("own:")), "{steps:?}");

    let mut fresh = store();
    fresh.restore_backup(&text).unwrap();
    let steps = fresh.settings().unwrap().weight_steps;
    assert_eq!(steps.get("press"), Some(&5000));
    let own = fresh.exercises("Towel", None).unwrap()[0].id.clone();
    assert_eq!(steps.get(&own), Some(&2000));
    assert_eq!(fresh.write_backup(1).unwrap(), text);

    // A step for what the file does not have stops nothing.
    file["settings"]["weight_steps"]["gone"] = 5000.into();
    fresh.restore_backup(&file.to_string()).unwrap();
    assert_eq!(fresh.settings().unwrap().weight_steps.get("gone"), None);

    file["settings"]
        .as_object_mut()
        .unwrap()
        .remove("weight_steps");
    fresh.restore_backup(&file.to_string()).unwrap();
    assert!(fresh.settings().unwrap().weight_steps.is_empty());
}
