//! What to do when the machine one needs is taken.
use crate::{Exercise, Kind, Store};
use anyhow::{Context, Result};

/// How many are offered.
const OFFERED: usize = 3;

/// Of the well known ones, those too hard for someone who has not done them: a body weight to pull
/// or push up, a balance on one leg, a heavy bar to get into place and keep there. A plan may
/// still name them. A new one in `common.json` belongs here or not: decide.
const HARD: [&str; 12] = [
    "barbell-bench-press",
    "barbell-bent-over-row",
    "barbell-deadlift",
    "barbell-hip-thrust",
    "barbell-incline-bench-press",
    "barbell-overhead-press",
    "barbell-romanian-deadlift",
    "barbell-squat",
    "chin-ups",
    "dumbbell-bulgarian-split-squat",
    "parallel-bar-dips",
    "pull-ups",
];

/// The same movement under two ids: with one of them offered, the other is not.
const TWINS: [(&str, &str); 1] = [("dumbbell-row-unilateral", "dumbbell-single-arm-row")];

/// Equipment that stands in one place, which someone else can have.
const STATIONS: [&str; 6] = [
    "Machine",
    "Cable",
    "Smith machine",
    "Rack",
    "Back extension bench",
    "Bench",
];

/// The catalogue says "Machine" and not which one, so the id of the exercise has to. The first
/// line with a word of it counts; a machine that none names is its exercise's own.
const MACHINES: [(&str, &[&str]); 16] = [
    ("pulldown", &["pulldown", "pull-down"]),
    ("rower", &["rowing"]),
    ("leg press", &["leg-press", "calf-press"]),
    ("hack squat", &["hack-squat"]),
    ("leg extension", &["leg-extension"]),
    ("pec deck", &["pec-fly", "pec-deck"]),
    ("chest press", &["chest-press"]),
    ("overhead press", &["overhead-press", "military-press"]),
    ("t-bar row", &["t-bar-row"]),
    ("row machine", &["-row"]),
    ("hip abductor", &["hip-abduction", "hip-adduction"]),
    ("standing calf raise", &["standing-calf-raise"]),
    (
        "assisted pull-up and dip",
        &["assisted-pull-up", "machine-dips"],
    ),
    ("treadmill", &["treadmill"]),
    ("back extension machine", &["machine-back-extension"]),
    ("glute kickback", &["glute-kickback"]),
];

/// On a cable, what is not the tower: the other cable exercises share that.
const CABLE_MACHINES: [(&str, &[&str]); 2] = [
    ("pulldown", &["pulldown", "pull-down"]),
    (
        "seated row",
        &[
            "seated-cable-row",
            "cable-seated-single-arm-row",
            "cable-supinating-row",
            "bench-mid-row",
        ],
    ),
];

/// The place an exercise needs, if it needs one that can be taken.
fn station(exercise: &Exercise) -> Option<&str> {
    let has = |label: &str| exercise.equipment.iter().any(|e| e == label);
    let named = |list: &[(&'static str, &[&str])]| {
        list.iter()
            .find(|(_, words)| words.iter().any(|w| exercise.id.contains(w)))
            .map(|&(station, _)| station)
    };
    if has("Cable") {
        Some(named(&CABLE_MACHINES).unwrap_or("cable tower"))
    } else if has("Machine") {
        Some(named(&MACHINES).unwrap_or(&exercise.id))
    } else if has("Bench") && !has("Smith machine") {
        // The one with uprights for a bar, or any that is free.
        Some(if has("Barbell") || has("EZ bar") {
            "barbell bench"
        } else {
            "bench"
        })
    } else {
        STATIONS.into_iter().find(|&label| has(label))
    }
}

impl Store {
    /// Up to three exercises for a row of the running workout that do without its station: the
    /// plan's own swaps, then others for the same main muscle with other equipment, those done
    /// lately first and then the well known.
    pub fn swaps_without(&self, workout_exercise_id: i64) -> Result<Vec<Exercise>> {
        let workout = self.active_workout()?.context("No workout is running")?;
        let row = workout
            .exercises
            .iter()
            .find(|e| e.id == workout_exercise_id)
            .context("That exercise is not in the workout")?;
        let taken = &row.exercise;
        let free = |e: &Exercise| {
            station(taken).is_none_or(|s| station(e) != Some(s))
                && workout.exercises.iter().all(|r| r.exercise.id != e.id)
        };
        let mut found: Vec<Exercise> = Vec::new();
        for id in &row.alternatives {
            let exercise = self.exercise(id)?;
            if found.len() < OFFERED && free(&exercise) {
                found.push(exercise);
            }
        }
        // Only what was done or is well known: the rest of the catalogue holds many drills.
        let mut ids = self.recent_exercise_ids(u32::MAX)?;
        let new = self.common_ids()?;
        ids.extend(new.into_iter().filter(|id| !HARD.contains(&id.as_str())));
        let main = taken.muscles.first().map(|m| &m.name);
        for id in ids {
            if found.len() == OFFERED {
                break;
            }
            let e = self.exercise(&id)?;
            // The catalogue files rows under the upper back. They are what stands in for a lat
            // machine without pulling up one's own weight.
            let theirs = e.muscles.first().map(|m| &m.name);
            let row_for_lats = main.is_some_and(|m| m == "Lats")
                && theirs.is_some_and(|m| m == "Upper Back")
                && e.id.split('-').any(|word| word == "row");
            let twin = TWINS
                .iter()
                .any(|&(one, other)| e.id == other && found.iter().any(|f| f.id == one));
            let fits = (theirs == main || row_for_lats) && !twin
                // Sets of reps for sets of reps, a hold for a hold.
                && (e.kind == taken.kind || !e.kind.is_timed() && !taken.kind.is_timed())
                // Help with a lift is not swapped for the lift without it.
                && (taken.kind != Kind::BodyweightAssisted || !matches!(e.kind, Kind::BodyweightReps | Kind::BodyweightAdded))
                && !e.equipment.is_empty()
                && !e
                    .equipment
                    .iter()
                    .any(|l| STATIONS.contains(&l.as_str()) && taken.equipment.contains(l));
            if fits && free(&e) && found.iter().all(|f| f.id != e.id) {
                found.push(e);
            }
        }
        Ok(found)
    }
}
