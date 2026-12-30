//! "Machine taken?": what can be done without it, on the real catalogue.
mod common;
use common::{item, kg, plan, routine};
use fit_core::*;

fn store() -> Store {
    let mut s = Store::open(":memory:").unwrap();
    s.sync_catalog(
        include_str!("../../../assets/catalog.json"),
        include_str!("../../../assets/kinds.json"),
        include_str!("../../../assets/common.json"),
    )
    .unwrap();
    s
}

/// What is offered for the first of `rows`, each an exercise with the swaps its plan has for it.
fn offered(s: &mut Store, rows: &[(&str, &[&str])]) -> Vec<String> {
    let exercises = rows
        .iter()
        .map(|(id, swaps)| RoutineExercise {
            alternatives: swaps.iter().map(|&a| a.into()).collect(),
            ..item(id, vec![plan(Values::default())])
        })
        .collect();
    let id = s.save_routine(routine("Day", exercises)).unwrap();
    let workout = s.start_workout(Some(id), 1_000_000).unwrap();
    let found = s.swaps_without(workout.exercises[0].id).unwrap();
    s.discard_workout().unwrap();
    found.into_iter().map(|e| e.id).collect()
}

fn done_before(s: &mut Store, id: &str, at_ms: i64) {
    let day = s
        .save_routine(routine("Before", vec![item(id, vec![plan(kg(20, 10))])]))
        .unwrap();
    let workout = s.start_workout(Some(day), at_ms).unwrap();
    s.complete_set(workout.exercises[0].sets[0].id, at_ms)
        .unwrap();
    s.finish_workout("Before".into(), String::new(), at_ms + 1, false)
        .unwrap();
}

#[test]
fn a_taken_pulldown_offers_no_pulldown() {
    let mut s = store();
    let found = offered(
        &mut s,
        &[(
            "lat-pulldown",
            &[
                "wide-grip-lat-pulldown",
                "neutral-grip-lat-pulldown",
                "single-arm-lat-pulldown",
                "dumbbell-row-unilateral",
                "straight-arm-lat-pulldown",
            ],
        )],
    );
    assert_eq!(found[0], "dumbbell-row-unilateral", "{found:?}");
    assert!(found.iter().all(|id| !id.contains("pulldown")), "{found:?}");
    assert_eq!(found.len(), 2, "{found:?}");
}

#[test]
fn the_plans_swaps_come_first_then_the_same_muscle_done_before() {
    let mut s = store();
    let fresh = offered(&mut s, &[("lat-pulldown", &[])]);
    assert_eq!(
        fresh,
        ["machine-seated-cable-row", "dumbbell-single-arm-row"],
        "rows, for someone who cannot pull up"
    );
    done_before(&mut s, "band-pullover", 1000);
    done_before(&mut s, "chin-ups", 2000);
    let found = offered(&mut s, &[("lat-pulldown", &["machine-seated-cable-row"])]);
    assert_eq!(
        found,
        ["machine-seated-cable-row", "chin-ups", "band-pullover"]
    );
}

#[test]
fn one_station_under_two_names_is_still_one() {
    let mut s = store();
    for (taken, same) in [
        ("machine-pec-fly", "reverse-pec-deck"),
        ("machine-leg-press", "calf-press"),
        ("barbell-bench-press", "barbell-close-grip-bench-press"),
        ("machine-seated-cable-row", "wide-grip-seated-cable-row"),
        ("cable-rope-pushdown", "cable-bar-curl"),
        ("treadmill-walk", "incline-treadmill-walk"),
    ] {
        let found = offered(&mut s, &[(taken, &[same])]);
        assert!(!found.contains(&same.to_string()), "{taken}: {found:?}");
    }
}

#[test]
fn the_hard_ones_are_offered_only_to_who_has_done_them() {
    let mut s = store();
    for (taken, hard) in [
        ("lat-pulldown", "pull-ups"),
        ("lat-pulldown", "chin-ups"),
        ("machine-chest-press", "barbell-bench-press"),
        ("machine-chest-press", "barbell-incline-bench-press"),
        ("machine-chest-press", "parallel-bar-dips"),
        ("machine-leg-extension", "barbell-squat"),
        ("machine-leg-extension", "dumbbell-bulgarian-split-squat"),
        ("barbell-hip-thrust", "barbell-deadlift"),
        ("machine-hip-thrust", "barbell-hip-thrust"),
        ("seated-leg-curl", "barbell-romanian-deadlift"),
        ("machine-seated-cable-row", "barbell-bent-over-row"),
        ("machine-chest-press", "barbell-overhead-press"),
    ] {
        let mut s2 = store();
        let fresh = offered(&mut s2, &[(taken, &[])]);
        assert!(!fresh.contains(&hard.to_string()), "{taken}: {fresh:?}");
        // A plan that names it knows whom it is for.
        let planned = offered(&mut s2, &[(taken, &[hard])]);
        // The overhead press is for another muscle: only a plan offers it for the chest.
        assert_eq!(planned[0], hard, "{taken}");
        if hard != "barbell-overhead-press" {
            done_before(&mut s2, hard, 1000);
            let found = offered(&mut s2, &[(taken, &[])]);
            assert!(found.contains(&hard.to_string()), "{taken}: {found:?}");
        }
    }
    // And in one who has done nothing, none of them for anything on a station.
    let hard = [
        "pull-ups",
        "chin-ups",
        "parallel-bar-dips",
        "dumbbell-bulgarian-split-squat",
    ];
    for taken in [
        "lat-pulldown",
        "machine-leg-press",
        "machine-pec-fly",
        "cable-rope-pushdown",
    ] {
        let found = offered(&mut s, &[(taken, &[])]);
        assert!(
            found.iter().all(|id| !hard.contains(&id.as_str())),
            "{taken}: {found:?}"
        );
    }
}

#[test]
fn one_movement_under_two_names_is_offered_once() {
    let mut s = store();
    let found = offered(&mut s, &[("lat-pulldown", &["dumbbell-row-unilateral"])]);
    assert_eq!(
        found,
        ["dumbbell-row-unilateral", "machine-seated-cable-row"]
    );
}

#[test]
fn what_is_already_in_the_workout_is_not_offered() {
    let mut s = store();
    let found = offered(
        &mut s,
        &[
            ("lat-pulldown", &["machine-seated-cable-row"]),
            ("machine-seated-cable-row", &[]),
            ("dumbbell-single-arm-row", &[]),
        ],
    );
    assert_eq!(found, Vec::<String>::new());
}

#[test]
fn who_needs_help_to_pull_up_is_not_told_to_do_it_without() {
    let mut s = store();
    let found = offered(&mut s, &[("machine-assisted-pull-up", &["lat-pulldown"])]);
    assert_eq!(
        found,
        [
            "lat-pulldown",
            "machine-seated-cable-row",
            "dumbbell-single-arm-row"
        ]
    );
}

/// Each exercise of our plans on a machine, bench, rack or cable, with the swaps the plan has for
/// it, and every id the plans name at all.
fn plan_rows(
    s: &Store,
) -> (
    std::collections::BTreeSet<(String, Vec<String>)>,
    std::collections::BTreeSet<String>,
) {
    let mut rows = std::collections::BTreeSet::new();
    let mut named = std::collections::BTreeSet::new();
    let plans = concat!(env!("CARGO_MANIFEST_DIR"), "/../../assets/plans");
    for file in std::fs::read_dir(plans).unwrap() {
        let text = std::fs::read_to_string(file.unwrap().path()).unwrap();
        let plan: serde_json::Value = serde_json::from_str(&text).unwrap();
        for routine in plan["routines"].as_array().unwrap() {
            for e in routine["exercises"].as_array().unwrap() {
                let id = e["id"].as_str().unwrap().to_string();
                let swaps: Vec<String> = e["swaps"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(|a| a.as_str().unwrap().to_string())
                    .collect();
                named.insert(id.clone());
                named.extend(swaps.iter().cloned());
                let station = s.exercise(&id).unwrap().equipment.iter().any(|label| {
                    [
                        "Machine",
                        "Cable",
                        "Bench",
                        "Smith machine",
                        "Rack",
                        "Back extension bench",
                    ]
                    .contains(&label.as_str())
                });
                if station {
                    rows.insert((id, swaps));
                }
            }
        }
    }
    (rows, named)
}

/// Every exercise on a machine, bench, rack or cable in our plans, and what is offered for it to
/// someone with no history. One line for each set of swaps the plans give it.
#[test]
fn what_our_plans_offer() {
    let mut s = store();
    let (rows, _) = plan_rows(&s);
    let mut table = String::new();
    for (id, swaps) in rows {
        let swaps: Vec<&str> = swaps.iter().map(String::as_str).collect();
        let found = offered(&mut s, &[(&id, &swaps)]);
        table.push_str(&format!("{id}: {}\n", found.join(", ")));
    }
    let file = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/swaps.txt");
    if std::env::var_os("UPDATE_SWAPS").is_some() {
        std::fs::write(file, &table).unwrap();
    }
    assert_eq!(
        table,
        std::fs::read_to_string(file).unwrap_or_default(),
        "read the changes, then: UPDATE_SWAPS=1 cargo test"
    );
}

/// `tool/thumbs/offers.json` is what has a moving picture beyond what the plans name: all the rule
/// accepts for them from someone with no history, also what only comes up when the first three
/// are in the workout already.
#[test]
fn every_offer_is_listed_for_its_picture() {
    let mut s = store();
    let (rows, named) = plan_rows(&s);
    let mut all = std::collections::BTreeSet::new();
    for (id, swaps) in &rows {
        let swaps: Vec<&str> = swaps.iter().map(String::as_str).collect();
        let mut seen: Vec<String> = Vec::new();
        loop {
            let mut workout: Vec<(&str, &[&str])> = vec![(id, &swaps)];
            workout.extend(seen.iter().map(|id| (id.as_str(), &[] as &[&str])));
            let more = offered(&mut s, &workout);
            if more.is_empty() {
                break;
            }
            seen.extend(more);
        }
        all.extend(seen);
    }
    let beyond: Vec<&String> = all.difference(&named).collect();
    let text = format!(
        "{}\n",
        serde_json::to_string_pretty(&beyond)
            .unwrap()
            .replace("\n  ", "\n ")
    );
    let file = concat!(env!("CARGO_MANIFEST_DIR"), "/../../tool/thumbs/offers.json");
    if std::env::var_os("UPDATE_SWAPS").is_some() {
        std::fs::write(file, &text).unwrap();
    }
    assert_eq!(
        text,
        std::fs::read_to_string(file).unwrap(),
        "UPDATE_SWAPS=1 cargo test, then make the pictures: tool/thumbs/README.md"
    );
}
