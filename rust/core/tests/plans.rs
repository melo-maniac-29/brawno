mod common;
use std::collections::{BTreeSet, HashMap, HashSet};

use common::*;
use fit_core::catalog::is_strength;
use fit_core::*;
use serde_json::{json, Value};

const GOOD: &str = r#"{"format":1,"title":"Two days","author":"Ana","place":"gym","days":2,"routines":[
 {"name":"A","exercises":[
  {"id":"press","notes":"Slow","swaps":["machine"],"sets":[
    {"type":"warm-up","reps":[12,12],"rest":60},{"count":3,"reps":[8,12],"rest":90}]},
  {"id":"plank","sets":[{"count":2,"seconds":30,"rest":0}]}]},
 {"name":"B","exercises":[{"id":"row","sets":[{"count":2,"reps":[10,10],"rest":60}]}]}]}"#;

/// Takes a plan into use, its routines on the first days of the week.
fn take(s: &mut Store, routines: Vec<Routine>) -> Result<Vec<i64>> {
    let days = (0..7u32)
        .map(|i| ((i as usize) < routines.len()).then_some(i))
        .collect();
    let week = s.use_plan_week("Week".into(), routines, days, "2026-12-28".into())?;
    let week = s.weeks()?.into_iter().find(|w| w.id == week).unwrap();
    Ok(week.days.into_iter().flatten().collect())
}

fn refused(json: &str) -> String {
    format!("{:#}", store().read_plan(json).unwrap_err())
}

#[test]
fn a_plan_becomes_normal_routines() {
    let mut s = store();
    let plan = s.read_plan(GOOD).unwrap();
    assert_eq!(
        (plan.title.as_str(), plan.author.as_str(), plan.days),
        ("Two days", "Ana", 2)
    );
    assert_eq!(plan.place, Place::Gym);
    let press = &plan.routines[0].exercises[0];
    assert_eq!(press.alternatives, ["machine"]);
    assert_eq!(press.notes, "Slow");
    assert_eq!(press.sets.len(), 4);
    assert_eq!(press.sets[0].set_type, SetType::WarmUp);
    assert_eq!(press.sets[1].target.reps, Some(8));
    assert_eq!(press.sets[1].reps_max, Some(12));
    assert_eq!(press.sets[1].target.weight_grams, None);
    // "10 to 10" is just 10.
    assert_eq!(
        plan.routines[1].exercises[0].sets[0].reps_max, None,
        "a range of one number is not a range"
    );
    assert_eq!(
        plan.routines[0].exercises[1].sets[1].target.duration_s,
        Some(30)
    );

    upper(&mut s);
    let ids = take(&mut s, plan.routines).unwrap();
    let names: Vec<_> = s.routines().unwrap().into_iter().map(|r| r.name).collect();
    assert_eq!(names, ["Upper", "A", "B"]);
    assert!(s.start_workout(Some(ids[0]), 1).is_ok());
}

#[test]
fn saving_a_plan_is_all_or_nothing() {
    let mut s = store();
    let mut routines = s.read_plan(GOOD).unwrap().routines;
    routines[1].name = " ".into();
    assert!(take(&mut s, routines).is_err());
    assert!(s.routines().unwrap().is_empty());
}

#[test]
fn a_plan_never_overwrites_a_routine() {
    let mut s = store();
    let mine = upper(&mut s);
    let mut routines = s.read_plan(GOOD).unwrap().routines;
    routines[0].id = mine;
    take(&mut s, routines).unwrap();
    assert_eq!(s.routines().unwrap()[0].name, "Upper");
    assert_eq!(s.routines().unwrap().len(), 3);
}

#[test]
fn bad_plans_are_refused_with_a_reason() {
    for (from, to, reason) in [
        ("\"format\":1", "\"format\":2", "newer version"),
        ("\"days\":2", "\"days\":0", "days"),
        ("\"days\":2", "\"days\":8", "days"),
        ("\"title\":\"Two days\"", "\"title\":\" \"", "title"),
        ("\"id\":\"row\"", "\"id\":\"nope\"", "nope"),
        ("\"id\":\"row\"", "\"id\":\"custom:1\"", "custom:1"),
        ("[\"machine\"]", "[\"nope\"]", "nope"),
        ("\"reps\":[8,12]", "\"reps\":[12,8]", "reps"),
        ("\"reps\":[8,12]", "\"reps\":[0,12]", "reps"),
        ("\"reps\":[8,12]", "\"seconds\":30", "reps"),
        ("\"seconds\":30", "\"reps\":[5,5]", "time"),
        ("\"count\":3", "\"count\":0", "sets"),
        ("\"count\":3", "\"count\":4000000000", "sets"),
        ("\"rest\":90", "\"rest\":-1", "rest"),
        ("\"rest\":90", "\"rset\":90", "rest"),
    ] {
        let changed = GOOD.replacen(from, to, 1);
        assert_ne!(changed, GOOD, "{from}");
        let said = refused(&changed);
        assert!(said.contains(reason), "{to}: {said}");
    }
    assert!(refused("not json").contains("not valid"));
    assert!(refused(&" ".repeat(300_000)).contains("too large"));
}

#[test]
fn a_new_extra_field_opens_in_the_app_but_not_for_publishing() {
    let newer = GOOD.replacen("\"days\":2", "\"days\":2,\"level\":\"hard\"", 1);
    assert_eq!(store().read_plan(&newer).unwrap().days, 2);
    let said = store().check_plan(&newer).unwrap_err().to_string();
    assert!(said.contains("level"), "{said}");
    assert!(store().check_plan(GOOD).is_ok());
}

/// What a plan trains, roughly: biceps and triceps apart, so that they may follow each other.
fn group(muscle: &str) -> Option<&'static str> {
    Some(match muscle {
        "Chest" => "chest",
        "Lats" | "Upper Back" => "back",
        "Front Delts" | "Side Delts" | "Rear Delts" => "shoulder",
        "Biceps" => "bicep",
        "Triceps" => "tricep",
        "Quads" => "quad",
        "Hamstrings" => "hamstring",
        "Glutes" => "glute",
        "Calves" => "calf",
        "Core" | "Obliques" => "core",
        _ => return None,
    })
}

/// Every group, the fewest weekly sets it should get with one, two, three, four and more days of
/// strength work, and the words one of which `about` says where it gets fewer.
const GROUPS: &[(&str, [f64; 5], &[&str])] = &[
    ("chest", [2., 4., 6., 8., 9.], &["chest"]),
    ("back", [2., 4., 6., 8., 9.], &["back"]),
    ("shoulder", [2., 4., 6., 8., 9.], &["shoulder"]),
    ("quad", [2., 4., 6., 8., 9.], &["leg"]),
    ("hamstring", [2., 4., 6., 8., 9.], &["leg", "hamstring"]),
    ("glute", [2., 4., 6., 8., 9.], &["glute"]),
    ("bicep", [1., 2., 2., 2., 2.], &["arm"]),
    ("tricep", [1., 2., 2., 2., 2.], &["arm"]),
    ("calf", [0., 2., 2., 2., 2.], &["calf", "calves"]),
    ("core", [1., 2., 2., 2., 2.], &["core", "middle"]),
];

/// More than this a week is more than the research asks of anyone.
const MOST_SETS: f64 = 24.;

/// Equipment a small neighbourhood gym has beside its machines.
const SMALL_GYM: &[&str] = &[
    "Bench",
    "Bike",
    "Cable",
    "Dumbbells",
    "No equipment",
    "Step or box",
];

/// Whether the app counts its sets for a muscle.
fn strong(s: &Store, id: &str) -> bool {
    is_strength(id, s.exercise(id).unwrap().kind)
}

/// The working sets a session gives each group: a whole one to a main muscle, half to a helper.
fn lifted(s: &Store, r: &Routine) -> HashMap<&'static str, f64> {
    let mut sets = HashMap::new();
    for e in &r.exercises {
        if e.section != Section::Workout || !strong(s, &e.exercise_id) {
            continue;
        }
        let working = e.sets.iter().filter(|s| s.set_type != SetType::WarmUp);
        let working = working.count() as f64;
        let mut shares = HashMap::new();
        for m in s.exercise(&e.exercise_id).unwrap().muscles {
            if let Some(group) = group(&m.name) {
                let most = shares.entry(group).or_insert(0.0_f64);
                *most = most.max(m.share);
            }
        }
        for (group, share) in shares {
            let part = match share {
                x if x >= 0.9 => 1.,
                x if x >= 0.5 => 0.5,
                _ => 0.,
            };
            *sets.entry(group).or_insert(0.) += part * working;
        }
    }
    sets
}

/// The groups a workout gives four sets or more as the main muscle, core aside.
fn hard(s: &Store, r: &Routine) -> HashSet<&'static str> {
    let mut sets = HashMap::new();
    let lifts = r
        .exercises
        .iter()
        .filter(|e| e.section == Section::Workout && strong(s, &e.exercise_id));
    for e in lifts {
        let muscles = s.exercise(&e.exercise_id).unwrap().muscles;
        let main = muscles.iter().max_by(|a, b| a.share.total_cmp(&b.share));
        if let Some(group) = main.and_then(|m| group(&m.name)) {
            let working = e.sets.iter().filter(|s| s.set_type != SetType::WarmUp);
            *sets.entry(group).or_insert(0) += working.count();
        }
    }
    sets.into_iter()
        .filter(|&(group, count)| group != "core" && count >= 4)
        .map(|(group, _)| group)
        .collect()
}

/// Whether it is a day of strength work, not an easy one.
fn strength(sets: &HashMap<&str, f64>) -> bool {
    sets.values().sum::<f64>() >= 10.
}

/// Whether any of the exercise's muscles with at least this share is one of these.
fn works(s: &Store, id: &str, least: f64, muscles: &[&str]) -> bool {
    let e = s.exercise(id).unwrap();
    e.muscles
        .iter()
        .any(|m| m.share >= least && muscles.contains(&m.name.as_str()))
}

/// Warm up, workout and stretch, each fit for what the workout trains.
fn check_parts(s: &Store, r: &Routine, place: Place, shown: &str) {
    let part = |section| -> Vec<&RoutineExercise> {
        r.exercises
            .iter()
            .filter(|e| e.section == section)
            .collect()
    };
    let (warm, work, stretch) = (
        part(Section::WarmUp),
        part(Section::Workout),
        part(Section::Stretch),
    );
    assert!(work.len() >= 3, "{shown}: workout");

    // A few easy minutes, then two or three loosening moves.
    let (raise, moves) = warm.split_first().expect(shown);
    let time = raise.sets[0].target.duration_s.expect(shown);
    if place == Place::Gym {
        assert_eq!(time, 300, "{shown}: five easy minutes on a machine");
        let equipment = s.exercise(&raise.exercise_id).unwrap().equipment;
        assert!(
            equipment.iter().any(|q| q == "Bike" || q == "Machine"),
            "{shown}"
        );
        assert!(!raise.alternatives.is_empty(), "{shown}: a swap");
    } else {
        assert!(time >= 120, "{shown}: get warm first");
    }
    assert!((2..=3).contains(&moves.len()), "{shown}: loosening moves");

    // Each half of the body the workout trains hard is moved in the warm-up.
    const LOWER: &[&str] = &["Quads", "Hamstrings", "Glutes"];
    const UPPER: &[&str] = &[
        "Chest",
        "Lats",
        "Upper Back",
        "Front Delts",
        "Side Delts",
        "Rear Delts",
    ];
    let sets = lifted(s, r);
    for (groups, muscles) in [
        (&["quad", "hamstring", "glute"][..], LOWER),
        (&["chest", "back", "shoulder"][..], UPPER),
    ] {
        if groups.iter().any(|g| sets.get(g).is_some_and(|&n| n >= 4.)) {
            assert!(
                moves.iter().any(|e| works(s, &e.exercise_id, 0.5, muscles)),
                "{shown}: nothing warms up {groups:?}"
            );
        }
    }

    // The first lift in reps with a weight comes after practice.
    if let Some(first) = work.first() {
        if s.exercise(&first.exercise_id).unwrap().kind == Kind::WeightReps {
            assert_eq!(first.sets[0].set_type, SetType::WarmUp, "{shown}: practice");
        }
    }

    // Two to four stretches or slow moves, for muscles that were used.
    assert!((2..=4).contains(&stretch.len()), "{shown}: stretches");
    let used: HashSet<String> = warm
        .iter()
        .chain(&work)
        .flat_map(|e| s.exercise(&e.exercise_id).unwrap().muscles)
        .filter(|m| m.share >= 0.35)
        .map(|m| m.name)
        .collect();
    for e in &stretch {
        let muscles = s.exercise(&e.exercise_id).unwrap().muscles;
        assert!(
            muscles
                .iter()
                .any(|m| m.share >= 0.5 && used.contains(&m.name)),
            "{shown}: {} stretches nothing used",
            e.exercise_id
        );
        for set in &e.sets {
            assert!(
                set.target.duration_s.is_none_or(|t| t == 30) && e.sets.len() <= 2,
                "{shown}: {}",
                e.exercise_id
            );
        }
    }
}

/// Whether the exercise loads the legs and lower back heavily: a squat or a hinge with a barbell,
/// a barbell row held bent over, or a dumbbell squat, hinge or row in few enough reps to be heavy.
/// A row with the chest supported loads neither.
fn heavy_squat_or_hinge(e: &RoutineExercise) -> bool {
    const BARBELL: &[&str] = &[
        "barbell-squat",
        "front-squat",
        "pause-squat",
        "barbell-deadlift",
        "sumo-deadlift",
        "barbell-romanian-deadlift",
        "good-mornings",
        "barbell-bent-over-row",
    ];
    let id = e.exercise_id.as_str();
    let dumbbell = id.contains("dumbbell")
        && (id.ends_with("squat") || id.contains("deadlift") || id.contains("-row-"))
        && !id.contains("upright")
        && !id.contains("chest-supported");
    let heavy = |s: &&PlannedSet| {
        let top = s.reps_max.or(s.target.reps);
        s.set_type != SetType::WarmUp
            && (BARBELL.contains(&id) || dumbbell && top.is_some_and(|reps| reps <= 10))
    };
    e.sets.iter().filter(heavy).count() >= 3
}

/// What a start week may have in it, swaps too: nothing else is for someone new.
const GYM_START: &[&str] = &[
    "90-90-hip-switches",
    "arm-circles-front-back",
    "bird-dog",
    "bodyweight-alternating-lateral-lunge",
    "bodyweight-squat-to-stand",
    "cable-bar-curl",
    "cable-bar-pushdown",
    "cable-chest-press",
    "cable-crossover-rear-delt-fly",
    "cable-pallof-press",
    "cable-pec-fly",
    "cable-rope-pushdown",
    "cable-single-leg-laying-leg-curl",
    "cat-camel",
    "chest-supported-dumbbell-row",
    "childs-pose",
    "cycling-warmup",
    "dead-bug",
    "dumbbell-bench-press",
    "dumbbell-chest-fly",
    "dumbbell-curl",
    "dumbbell-goblet-split-squat",
    "dumbbell-goblet-squat",
    "dumbbell-incline-bench-press",
    "dumbbell-lateral-raise",
    "dumbbell-rear-delt-fly",
    "dumbbell-row-unilateral",
    "dumbbell-seated-overhead-press",
    "dumbbell-single-leg-calf-raise",
    "dumbbell-squat",
    "dumbbell-stiff-leg-deadlift",
    "dumbbell-tricep-kickback",
    "elliptical",
    "front-plank-on-elbows",
    "glute-bridge",
    "hip-circles",
    "hip-hinge-drill",
    "incline-machine-chest-press",
    "knees-to-chest",
    "lat-pulldown",
    "leg-swings-front-to-back",
    "lying-leg-curl",
    "machine-chest-press",
    "machine-horizontal-leg-press",
    "machine-leg-extension",
    "machine-leg-press",
    "machine-pec-fly",
    "machine-seated-cable-row",
    "neutral-grip-lat-pulldown",
    "open-book-rotation",
    "pilates-mermaid",
    "quadruped-thoracic-rotation",
    "reverse-pec-deck",
    "seated-figure-four-stretch",
    "seated-leg-curl",
    "selectorized-overhead-press-machine",
    "single-arm-tricep-extension",
    "standing-calf-raise-machine",
    "standing-dumbbell-overhead-press",
    "standing-hamstring-stretch",
    "standing-quad-stretch",
    "standing-wall-shoulder-opening-stretch",
    "steady-state-ride",
    "steady-state-rowing-machine",
    "treadmill-walk",
    "wall-calf-stretch",
];
const STEADY_START: &[&str] = &[
    "arm-circles-front-back",
    "bird-dog",
    "bodyweight-deadlift",
    "bodyweight-hip-abduction",
    "bodyweight-knee-push-ups",
    "bodyweight-squat",
    "dead-bug",
    "glute-bridge",
    "heel-and-toe-walks",
    "hip-circles",
    "marching-on-the-spot",
    "open-book-rotation",
    "seated-figure-four-stretch",
    "shadow-boxing",
    "single-leg-balance",
    "single-leg-balance-reach",
    "standing-hamstring-stretch",
    "standing-quad-stretch",
    "standing-wall-shoulder-opening-stretch",
    "wall-calf-stretch",
    "wall-sit",
];

/// Lifts that are done while fresh: first or second in the session.
const EARLY: &[&str] = &[
    "barbell-squat",
    "barbell-deadlift",
    "barbell-romanian-deadlift",
];

/// Moves on a small base, where one should have something to hold.
const BALANCE: &[&str] = &[
    "heel-and-toe-walks",
    "single-leg-balance",
    "single-leg-balance-reach",
];

/// Lifts that can pin a person under the bar.
const SPOTTED: &[&str] = &[
    "barbell-bench-press",
    "barbell-incline-bench-press",
    "barbell-squat",
];

/// What is unsafe or unfit in how a plan is dosed. Nothing, when it is sound.
fn faults(s: &Store, file: &str, plan: &Plan, about: &str) -> Vec<String> {
    let mut found = Vec::new();
    let approved = match plan.place {
        _ if !file.ends_with("-start") => None,
        Place::Gym => Some(GYM_START),
        _ => Some(STEADY_START),
    };
    if file.ends_with("steady-start") && !about.to_lowercase().contains("doctor") {
        found.push("no word of a doctor".to_string());
    }
    let start = approved.is_some();
    if start {
        let strong = |day: usize| {
            let routine = plan.week.get(day).copied().flatten();
            routine.is_some_and(|i| strength(&lifted(s, &plan.routines[i as usize])))
        };
        if (0..7).any(|day| strong(day) && strong((day + 1) % 7)) {
            found.push("two strength days in a row".to_string());
        }
    }
    for r in &plan.routines {
        let mut place_in_workout = 0;
        for e in &r.exercises {
            let id = e.exercise_id.as_str();
            let mut fault = |what: &str| found.push(format!("{}, {id}: {what}", r.name));
            let own = s.exercise(id).unwrap();
            let working = || e.sets.iter().filter(|s| s.set_type != SetType::WarmUp);
            if let Some(approved) = approved {
                for one in e.alternatives.iter().map(String::as_str).chain([id]) {
                    if !approved.contains(&one) {
                        fault(&format!("{one} is not approved for a start"));
                    }
                }
            }
            if start && working().count() > 3 {
                fault("more than 3 sets for a start");
            }
            if file.ends_with("steady-start")
                && id == "hip-circles"
                && !e.notes.to_lowercase().contains("hold")
            {
                fault("nothing to hold");
            }
            // A swap is done with the note of the exercise it stands in for.
            for one in e.alternatives.iter().map(String::as_str).chain([id]) {
                if SPOTTED.contains(&one) && !e.notes.contains("safety bars") {
                    fault(&format!("{one}: no word of the safety bars"));
                }
            }
            if e.sets.iter().any(|s| s.set_type == SetType::Failure) {
                fault("a set to failure");
            }
            let lowest = working().filter_map(|s| s.target.reps).min();
            let practice = e.sets.iter().filter(|s| s.set_type == SetType::WarmUp);
            if practice
                .filter_map(|s| s.target.reps)
                .any(|reps| lowest.is_some_and(|lowest| reps > lowest))
            {
                fault("practice with more reps than the work");
            }
            if BALANCE.contains(&id) && !e.notes.to_lowercase().contains("hold") {
                fault("a balance move with nothing to hold");
            }
            if e.section == Section::Workout {
                if EARLY.contains(&id) && place_in_workout > 1 {
                    fault("too late in the session");
                }
                place_in_workout += 1;
            }
            let lifting = e.section == Section::Workout && is_strength(id, own.kind);
            if lifting {
                if working().any(|s| !(30..=180).contains(&s.rest_s)) {
                    fault("rest outside 30 to 180 s");
                }
                let reps = working().flat_map(|s| [s.target.reps, s.reps_max]);
                if reps.flatten().any(|reps| !(4..=30).contains(&reps)) {
                    fault("reps outside 4 to 30");
                }
            }
            let main = own
                .muscles
                .iter()
                .max_by(|a, b| a.share.total_cmp(&b.share));
            let main = main.and_then(|m| group(&m.name));
            for other in &e.alternatives {
                let swap = s.exercise(other).unwrap();
                if swap.kind.is_timed() != own.kind.is_timed() {
                    fault(&format!("{other} is not counted the same way"));
                }
                let trains = swap
                    .muscles
                    .iter()
                    .any(|m| m.share >= 0.5 && group(&m.name) == main);
                if is_strength(id, own.kind) && main.is_some() && !trains {
                    fault(&format!("{other} trains something else"));
                }
            }
        }
    }
    found
}

const ASSETS: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../../assets");

/// A store with the whole catalogue.
fn shipped_store() -> Store {
    let read = |p: &str| std::fs::read_to_string(format!("{ASSETS}/{p}")).unwrap();
    let mut s = Store::open(":memory:").unwrap();
    s.sync_catalog(
        &read("catalog.json"),
        &read("kinds.json"),
        &read("common.json"),
    )
    .unwrap();
    s
}

/// The first word of gym talk in a title or a session's name, which say body parts instead.
fn jargon(name: &str) -> Option<String> {
    const JARGON: &[&str] = &[
        "circuit", "compound", "hinge", "incline", "lower", "mobility", "pull", "push", "split",
        "superset",
    ];
    let name = name.to_lowercase().replace("upper body", "");
    name.split(|c: char| !c.is_alphabetic())
        .find(|w| JARGON.contains(w) || *w == "upper")
        .map(String::from)
}

struct Shipped {
    file: String,
    plan: Plan,
    /// The exercises of each routine's workout.
    workouts: Vec<BTreeSet<String>>,
    /// Which routines are strength work.
    strength: Vec<bool>,
}

/// How much two sessions have in common, from 0 to 1.
fn alike(a: &BTreeSet<String>, b: &BTreeSet<String>) -> f64 {
    a.intersection(b).count() as f64 / a.union(b).count() as f64
}

#[test]
fn every_shipped_plan_is_complete_balanced_and_distinct() {
    let root = ASSETS;
    let mut s = shipped_store();
    let mut files: Vec<_> = std::fs::read_dir(format!("{root}/plans"))
        .unwrap()
        .map(|f| f.unwrap().path())
        .collect();
    files.sort();
    let mut titles = HashSet::new();
    let mut shipped = Vec::new();
    let mut table = format!("{:32}", "weekly sets");
    for (group, ..) in GROUPS {
        table += &format!("{group:>10}");
    }
    for path in files {
        let file = path.file_stem().unwrap().to_string_lossy().into_owned();
        let json = std::fs::read_to_string(&path).unwrap();
        s.check_plan(&json)
            .unwrap_or_else(|e| panic!("{file}: {e:#}"));
        let plan = s.read_plan(&json).unwrap();
        let written = fit_plan::read(&json, |id| Some(s.exercise(id).ok()?.kind.is_timed()))
            .unwrap_or_else(|e| panic!("{file}: {e:#}"));
        assert!(titles.insert(plan.title.clone()), "{file}: title twice");
        assert_eq!(jargon(&plan.title), None, "{file}: {}", plan.title);
        assert!(!written.about.is_empty(), "{file}: say who it is for");
        let about = written.about.to_lowercase();
        assert_eq!(faults(&s, &file, &plan, &about), [""; 0], "{file}");
        let mut names = HashSet::new();
        for (r, in_file) in plan.routines.iter().zip(&written.routines) {
            let name = &r.name;
            let shown = format!("{file}, {name}");
            assert!(names.insert(name), "{shown}: twice");
            assert_eq!(jargon(name), None, "{shown}");
            let lettered = name
                .split_whitespace()
                .any(|w| w.len() == 1 && w.chars().all(char::is_alphabetic) && w != "a");
            assert!(!lettered, "{shown}");
            assert!(
                in_file.exercises.is_sorted_by_key(|e| e.part),
                "{shown}: warm up, workout, stretch, in this order"
            );
            check_parts(&s, r, plan.place, &shown);
            for e in &r.exercises {
                let there: &[&str] = match plan.place {
                    Place::Gym => &[],
                    // The setup screen promises that no bench is needed.
                    Place::Dumbbells => &["Dumbbells", "No equipment"],
                    Place::None => &["No equipment"],
                };
                for id in e.alternatives.iter().chain([&e.exercise_id]) {
                    let equipment = s.exercise(id).unwrap().equipment;
                    assert!(
                        there.is_empty() || equipment.iter().all(|q| there.contains(&q.as_str())),
                        "{shown}: {id} needs {equipment:?}"
                    );
                }
                // Every machine can be replaced in a small gym, which has a pulldown.
                let equipment = s.exercise(&e.exercise_id).unwrap().equipment;
                let machine = equipment
                    .iter()
                    .any(|q| q == "Machine" || q == "Smith machine" || q == "Sled");
                if machine && !e.exercise_id.contains("lat-pulldown") {
                    assert!(
                        e.alternatives.iter().any(|id| id == "lat-pulldown"
                            || s.exercise(id)
                                .unwrap()
                                .equipment
                                .iter()
                                .all(|q| SMALL_GYM.contains(&q.as_str()))),
                        "{shown}: no swap for {} in a small gym",
                        e.exercise_id
                    );
                }
            }
        }

        let sets: Vec<_> = plan.routines.iter().map(|r| lifted(&s, r)).collect();
        let week = written.week_days();
        // A whole week: how much each group gets, and no hard work twice running.
        if plan.routines.len() > 1 {
            assert_eq!(plan.routines.len() as i64, plan.days, "{file}");
            let days = week.iter().flatten().map(|&i| &sets[i as usize]);
            let strength_days = days.clone().filter(|d| strength(d)).count();
            table += &format!("\n{file:32}");
            for (group, least, words) in GROUPS {
                let total = days.clone().filter_map(|d| d.get(group)).sum::<f64>() + 0.0;
                table += &format!("{total:>10}");
                let least = least[strength_days.clamp(1, 5) - 1];
                assert!(
                    total >= least || words.iter().any(|w| about.contains(w)),
                    "{file}: {total} sets of {group}, say so in the description"
                );
                assert!(total <= MOST_SETS, "{file}: {total} sets of {group}");
            }
            let hard: Vec<_> = plan.routines.iter().map(|r| hard(&s, r)).collect();
            for day in 0..7 {
                let (Some(a), Some(b)) = (week[day], week[(day + 1) % 7]) else {
                    continue;
                };
                let heavy = |i: u32| {
                    plan.routines[i as usize]
                        .exercises
                        .iter()
                        .any(heavy_squat_or_hinge)
                };
                assert!(
                    !(heavy(a) && heavy(b)),
                    "{file}: heavy squat or hinge work on day {day} and the next"
                );
                // No muscle gets four sets or more two days running, core aside.
                let both: Vec<_> = hard[a as usize].intersection(&hard[b as usize]).collect();
                assert!(both.is_empty(), "{file}: day {day} and the next: {both:?}");
            }
        }

        let workouts = plan
            .routines
            .iter()
            .map(|r| {
                r.exercises
                    .iter()
                    .filter(|e| e.section == Section::Workout)
                    .map(|e| e.exercise_id.clone())
                    .collect()
            })
            .collect();
        shipped.push(Shipped {
            file,
            strength: sets.iter().map(strength).collect(),
            workouts,
            plan,
        });
    }
    println!("{table}");

    // No two sessions of a week are nearly the same. Across plans neither, except where one plan is
    // another with days added.
    for (i, a) in shipped.iter().enumerate() {
        for (x, one) in a.workouts.iter().enumerate() {
            for other in &a.workouts[x + 1..] {
                assert!(alike(one, other) <= 0.5, "{}: {one:?} {other:?}", a.file);
            }
        }
        for b in &shipped[i + 1..] {
            let within =
                |a: &Shipped, b: &Shipped| a.workouts.iter().all(|w| b.workouts.contains(w));
            if within(a, b) || within(b, a) {
                continue;
            }
            for (x, one) in a.workouts.iter().enumerate() {
                for (y, other) in b.workouts.iter().enumerate() {
                    if a.strength[x] && b.strength[y] {
                        let same = alike(one, other);
                        assert!(same < 0.8, "{} and {}: {one:?} {other:?}", a.file, b.file);
                    }
                }
            }
        }
    }

    // What the first start can ask for has a week for two days or more, and every place has one
    // session for those who train once.
    for place in [Place::Gym, Place::Dumbbells, Place::None] {
        let days: BTreeSet<i64> = shipped
            .iter()
            .filter(|p| p.plan.place == place)
            .map(|p| p.plan.days)
            .collect();
        let most = match place {
            Place::Gym => 6,
            Place::Dumbbells => 5,
            Place::None => 4,
        };
        assert_eq!(days, (1..=most).collect(), "{place:?}");
    }
}

/// The first exercise of this id in the plan.
fn entry<'a>(plan: &'a mut Value, id: &str) -> &'a mut Value {
    plan["routines"]
        .as_array_mut()
        .unwrap()
        .iter_mut()
        .flat_map(|r| r["exercises"].as_array_mut().unwrap())
        .find(|e| e["id"] == id)
        .unwrap_or_else(|| panic!("no {id}"))
}

/// Moves the first routine's exercise behind the rest of its workout.
fn last(plan: &mut Value, id: &str) {
    let list = plan["routines"][0]["exercises"].as_array_mut().unwrap();
    let from = list.iter().position(|e| e["id"] == id).unwrap();
    let moved = list.remove(from);
    let to = list.iter().position(|e| e["part"] == "stretch").unwrap();
    list.insert(to, moved);
}

#[test]
fn a_broken_plan_is_caught() {
    const STEADY: &str = "none-3-02-steady-start";
    const GYM: &str = "gym-2-01-start";
    const FULL: &str = "gym-2-02-full-body";
    type Break = fn(&mut Value);
    let broken: &[(&str, Break, &str)] = &[
        (
            STEADY,
            |p| entry(p, "bird-dog")["id"] = json!("burpee"),
            "burpee is not approved",
        ),
        (
            GYM,
            |p| entry(p, "machine-leg-press")["id"] = json!("barbell-deadlift"),
            "barbell-deadlift is not approved",
        ),
        (
            FULL,
            |p| entry(p, "barbell-bench-press")["sets"][1]["rest"] = json!(0),
            "rest outside",
        ),
        (
            FULL,
            |p| entry(p, "barbell-bench-press")["sets"][1]["reps"] = json!([40, 40]),
            "reps outside",
        ),
        (
            FULL,
            |p| entry(p, "barbell-bench-press")["sets"][0]["reps"] = json!([12, 12]),
            "practice with more reps",
        ),
        (
            FULL,
            |p| entry(p, "barbell-bench-press")["sets"][1]["type"] = json!("failure"),
            "failure",
        ),
        (
            GYM,
            |p| entry(p, "machine-leg-press")["swaps"] = json!(["dumbbell-curl"]),
            "dumbbell-curl trains something else",
        ),
        (
            GYM,
            |p| entry(p, "seated-leg-curl")["swaps"] = json!(["front-plank-on-elbows"]),
            "not counted the same way",
        ),
        (FULL, |p| last(p, "barbell-squat"), "too late"),
        (
            STEADY,
            |p| entry(p, "single-leg-balance")["notes"] = json!("Each leg."),
            "nothing to hold",
        ),
        (STEADY, |p| p["about"] = json!("Gentle."), "doctor"),
        (
            STEADY,
            |p| p["week"] = json!([0, 1, null, null, 2, null, null]),
            "two strength days in a row",
        ),
        (
            GYM,
            |p| p["week"] = json!([0, null, null, null, null, null, 1]),
            "two strength days in a row",
        ),
        (
            GYM,
            |p| entry(p, "machine-leg-press")["sets"][1]["count"] = json!(4),
            "more than 3 sets",
        ),
        (
            STEADY,
            |p| entry(p, "hip-circles")["notes"] = json!("Each side."),
            "nothing to hold",
        ),
        (
            FULL,
            |p| entry(p, "barbell-squat")["notes"] = json!(""),
            "safety bars",
        ),
        (
            FULL,
            |p| entry(p, "barbell-bench-press")["notes"] = json!(""),
            "safety bars",
        ),
        (
            "gym-5-01-split",
            |p| entry(p, "barbell-incline-bench-press")["notes"] = json!(""),
            "safety bars",
        ),
        (
            "gym-5-01-split",
            |p| entry(p, "machine-hack-squat")["swaps"] = json!(["barbell-squat"]),
            "safety bars",
        ),
    ];
    let mut s = shipped_store();
    for (file, spoil, said) in broken {
        let json = std::fs::read_to_string(format!("{ASSETS}/plans/{file}.json")).unwrap();
        let mut value: Value = serde_json::from_str(&json).unwrap();
        spoil(&mut value);
        let about = value["about"].as_str().unwrap().to_string();
        let plan = s.read_plan(&value.to_string()).unwrap();
        let found = faults(&s, file, &plan, &about);
        assert!(found.iter().any(|f| f.contains(said)), "{said}: {found:?}");
    }
}

#[test]
fn gym_talk_is_found_in_a_name() {
    for name in [
        "Push, bench first",
        "Upper and lower, 4 days",
        "Hinge, row and shoulders",
        "Five day split",
    ] {
        assert!(jargon(name).is_some(), "{name}");
    }
    for name in [
        "Upper body 1",
        "Chest, shoulders and triceps",
        "Full body 2",
    ] {
        assert_eq!(jargon(name), None, "{name}");
    }
}

const PUSH: &str = r#"{"format":1,"title":"T","place":"none","days":2,"routines":[
 {"name":"Push","exercises":[{"id":"press","sets":[{"reps":[5,5],"rest":60}]}]},
 {"name":"Pull","exercises":[{"id":"row","sets":[{"reps":[5,5],"rest":60}]}]}]}"#;

fn week_of(days: i64, week: &str) -> anyhow::Result<Vec<Option<u32>>> {
    let json = PUSH.replacen("\"days\":2", &format!("\"days\":{days}{week}"), 1);
    fit_plan::read_strictly(&json, |_| Some(false)).map(|p| p.week_days())
}

#[test]
fn a_week_is_the_one_written_or_spread_by_the_days() {
    let (a, b, r) = (Some(0), Some(1), None);
    for (days, week) in [
        (1, [a, r, r, r, r, r, r]),
        (2, [a, r, r, b, r, r, r]),
        (3, [a, r, b, r, a, r, r]),
        (4, [a, b, r, a, b, r, r]),
        (5, [a, b, a, b, a, r, r]),
        (6, [a, b, a, b, a, b, r]),
        (7, [a, b, a, b, a, b, a]),
    ] {
        assert_eq!(week_of(days, "").unwrap(), week, "{days} days");
    }
    let written = week_of(2, r#","week":[null,null,null,null,null,0,1]"#).unwrap();
    assert_eq!(written, [r, r, r, r, r, a, b]);
}

#[test]
fn days_and_a_week_that_disagree_are_refused() {
    let week = r#","week":[0,1,0,1,0,1,null]"#;
    let said = format!("{:#}", week_of(2, week).unwrap_err());
    assert!(said.contains("2 days") && said.contains('6'), "{said}");
    assert!(week_of(6, week).is_ok());
}

#[test]
fn a_week_that_makes_no_sense_is_refused() {
    for (week, reason) in [
        ("[0,1]", "7 days"),
        ("[0,1,null,null,null,null,null,null]", "7 days"),
        ("[0,2,1,null,null,null,null]", "no routine 2"),
        ("[0,0,null,null,null,null,null]", "Every routine"),
        ("[null,null,null,null,null,null,null]", "all rest"),
        ("[0,-1,1,null,null,null,null]", "not valid"),
    ] {
        let said = format!(
            "{:#}",
            week_of(2, &format!(",\"week\":{week}")).unwrap_err()
        );
        assert!(said.contains(reason), "{week}: {said}");
    }
}

fn own_exercise(s: &mut Store, name: &str) -> String {
    let new = NewExercise {
        name: name.into(),
        kind: Kind::WeightReps,
        muscle: "Chest".into(),
        clip_id: Some("press".into()),
    };
    s.create_exercise(new).unwrap().id
}

/// Everything the file is about, from saved routines.
fn shared(s: &Store) -> String {
    let plan = Plan {
        title: "Mine".into(),
        about: String::new(),
        author: String::new(),
        place: Place::Gym,
        days: 2,
        week: vec![],
        routines: s.routines().unwrap(),
    };
    s.write_plan(plan).unwrap()
}

#[test]
fn a_written_plan_reads_back_the_same_without_weights() {
    let mut s = store();
    let plan = s.read_plan(GOOD).unwrap();
    let json = s.write_plan(plan.clone()).unwrap();
    assert_eq!(s.read_plan(&json).unwrap(), plan);

    upper(&mut s);
    let json = shared(&s);
    assert!(!json.contains("weight"), "{json}");
    let set = &s.read_plan(&json).unwrap().routines[0].exercises[0].sets[0];
    assert_eq!((set.target.reps, set.target.weight_grams), (Some(10), None));
}

#[test]
fn own_exercises_travel_with_the_plan() {
    let mut ana = store();
    let mine = own_exercise(&mut ana, "Towel press");
    let mut e = item("row", vec![plan(kg(20, 10))]);
    e.alternatives = vec![mine.clone()];
    ana.save_routine(routine("A", vec![item(&mine, vec![plan(kg(20, 10))]), e]))
        .unwrap();
    let json = shared(&ana);
    assert!(ana.check_plan(&json).is_ok());

    let mut ben = store();
    // Ben already has another exercise, so the plain numbers would clash.
    own_exercise(&mut ben, "Something else");
    let read = ben.read_plan(&json).unwrap();
    let id = read.routines[0].exercises[0].exercise_id.clone();
    assert_eq!(read.routines[0].exercises[1].alternatives[0], id);
    let got = ben.exercise(&id).unwrap();
    assert_eq!(
        (got.name.as_str(), got.clip_id.as_deref()),
        ("Towel press", Some("press"))
    );
    // Only looking at it leaves nothing in the library.
    assert!(ben.exercises("towel", None).unwrap().is_empty());
    // Looking or saving twice does not make a second one.
    let again = ben.read_plan(&json).unwrap();
    assert_eq!(again, read);
    take(&mut ben, again.routines).unwrap();
    assert_eq!(ben.exercises("towel", None).unwrap().len(), 1);
    // And it goes back to Ana as her own exercise.
    let back = ana.read_plan(&shared(&ben)).unwrap();
    assert_eq!(back.routines[0].exercises[0].exercise_id, mine);
    assert_eq!(ana.exercises("towel", None).unwrap().len(), 1);
}

#[test]
fn bad_own_exercises_are_refused() {
    let id = "own:0123456789abcdef0123456789abcdef";
    let own = format!(
        r#""days":2,"exercises":[{{"id":"{id}","name":"Towel press","kind":"weight-reps","muscle":"Chest","movement":"press"}}]"#
    );
    let good = GOOD.replacen("\"days\":2", &own, 1).replacen(
        "\"id\":\"row\"",
        &format!("\"id\":\"{id}\""),
        1,
    );
    assert!(store().read_plan(&good).is_ok());
    for (from, to, reason) in [
        ("own:0123", "own:012", "valid id"),
        ("Towel press", " ", "name"),
        ("Towel press", "Press \u{202e}", "cannot be shown"),
        ("\"Chest\"", "\"Wings\"", "Wings"),
        ("\"movement\":\"press\"", "\"movement\":\"nope\"", "nope"),
        ("weight-reps", "levitation", "levitation"),
    ] {
        let changed = good.replacen(from, to, 1);
        assert_ne!(changed, good, "{from}");
        let said = refused(&changed);
        assert!(said.contains(reason), "{to}: {said}");
    }
}

#[test]
fn a_backup_is_told_apart_from_a_bad_plan() {
    let mut s = store();
    upper(&mut s);
    let backup = s.write_backup(1).unwrap();
    // Most are larger than a plan may be: the reason is still that it is a backup.
    let large = format!("{}{}", backup, " ".repeat(300_000));
    for file in [&backup, &large] {
        assert_eq!(
            refused(file),
            "This is a backup, not a plan. Restore it from Settings."
        );
    }
    assert!(refused(r#"{"workouts":[]}"#).contains("not valid"));
    assert!(refused("[1,2]").contains("not valid"));
}

#[test]
fn a_plan_keeps_its_week_and_a_week_is_written() {
    let mut s = store();
    let spread = s.read_plan(GOOD).unwrap().week;
    assert_eq!(spread, [Some(0), None, None, Some(1), None, None, None]);
    let own = GOOD.replacen(
        "\"days\":2",
        "\"days\":3,\"week\":[null,1,0,null,null,null,1]",
        1,
    );
    let mut plan = s.read_plan(&own).unwrap();
    let week = vec![None, Some(1), Some(0), None, None, None, Some(1)];
    assert_eq!(plan.week, week);
    let written = s.write_plan(plan.clone()).unwrap();
    assert_eq!(s.read_plan(&written).unwrap().week, week);
    // A single routine is shared without one.
    plan.week = vec![];
    plan.routines.truncate(1);
    let written = s.write_plan(plan).unwrap();
    assert!(!written.contains("\"week\""), "{written}");
}

#[test]
fn a_plan_with_more_routines_than_days_is_written_and_read_again() {
    let mut s = store();
    let one_day = PUSH.replacen("\"days\":2", "\"days\":1", 1);
    let plan = s.read_plan(&one_day).unwrap();
    assert_eq!(plan.routines.len(), 2);
    let written = s.write_plan(plan.clone()).unwrap();
    assert_eq!(s.read_plan(&written).unwrap(), plan);
}

#[test]
fn exercises_noted_unseen_from_a_plan_go_again_unless_something_uses_them() {
    let id = "own:0123456789abcdef0123456789abcdef";
    let own = format!(
        r#""days":2,"exercises":[{{"id":"{id}","name":"Towel press","kind":"weight-reps","muscle":"Chest","movement":"press"}}]"#
    );
    let json = GOOD.replacen("\"days\":2", &own, 1).replacen(
        "\"id\":\"row\"",
        &format!("\"id\":\"{id}\""),
        1,
    );
    let mut s = store();
    let read = |s: &mut Store| s.read_plan(&json).unwrap().routines.remove(1);
    let unseen = read(&mut s).exercises[0].exercise_id.clone();
    let ids = [unseen.clone(), "press".to_string(), "no such".to_string()];
    s.forget_unseen(&ids).unwrap();
    assert!(s.exercise(&unseen).is_err());
    assert!(s.exercise("press").is_ok());
    // A workout that has it keeps it.
    let kept = read(&mut s);
    let id = kept.exercises[0].exercise_id.clone();
    s.start_unsaved(kept, 1).unwrap();
    s.forget_unseen(std::slice::from_ref(&id)).unwrap();
    assert!(s.exercise(&id).is_ok());
    // And so does being one's own to see.
    s.discard_workout().unwrap();
    let seen = read(&mut s);
    let id = seen.exercises[0].exercise_id.clone();
    s.keep_routine(seen.clone()).unwrap();
    let routine = s.routines().unwrap()[0].id;
    s.delete_routine(routine).unwrap();
    s.forget_unseen(std::slice::from_ref(&id)).unwrap();
    assert!(s.exercise(&id).is_ok());
}

#[test]
fn only_strength_work_counts_for_a_muscle() {
    let s = shipped_store();
    for (id, counts) in [
        ("barbell-squat", true),
        ("front-plank-on-elbows", true),
        ("dumbbell-farmer-carry", true),
        ("sled-push-pull", true),
        ("treadmill-walk", false),
        ("elliptical", false),
        ("shadow-boxing", false),
        ("marching-on-the-spot", false),
        ("jump-rope", false),
        ("single-leg-balance", false),
        ("jumping-jack", false),
        ("romanian-deadlift-hamstring-sweeps", false),
        ("knee-to-wall-ankle-dorsiflexion-test", false),
        ("thomas-test-hip-extension", false),
        ("supine-overhead-shoulder-flexion-test", false),
        ("knee-flexion-extension-range-of-motion", false),
        ("banded-ankle-dorsiflexion-mobilization", false),
        ("cat-camel", false),
        ("standing-quad-stretch", false),
    ] {
        let kind = s.exercise(id).unwrap().kind;
        assert_eq!(is_strength(id, kind), counts, "{id}");
    }
}
