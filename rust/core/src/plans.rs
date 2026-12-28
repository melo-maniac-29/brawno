//! Plans: sets of routines that people share. The shipped ones, and any from elsewhere, are the
//! same kind of file, described in docs/plan-format.md. A file is never trusted: everything in it
//! is checked here before it becomes routines.
use anyhow::{bail, ensure, Context};
use serde::Deserialize;

use crate::{
    catalog, routines, settings, Place, Plan, PlannedSet, Result, Routine, RoutineExercise,
    SetType, Store, Values,
};

/// The newest format this app reads.
const FORMAT: u32 = 1;
const MAX_BYTES: usize = 256 * 1024;
const MAX_ROUTINES: usize = 14;
const MAX_EXERCISES: usize = 30;
const MAX_SETS: usize = 20;

/// Read first, so a newer file says so instead of failing on a field we do not know.
#[derive(Deserialize)]
struct Header {
    format: u32,
}

#[derive(Deserialize)]
struct PlanFile {
    #[serde(rename = "format")]
    _format: u32,
    title: String,
    #[serde(default)]
    about: String,
    #[serde(default)]
    author: String,
    place: PlaceName,
    days: i64,
    routines: Vec<PlanRoutine>,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum PlaceName {
    Gym,
    Dumbbells,
    None,
}

#[derive(Deserialize)]
struct PlanRoutine {
    name: String,
    exercises: Vec<PlanExercise>,
}

#[derive(Deserialize)]
struct PlanExercise {
    id: String,
    #[serde(default)]
    notes: String,
    #[serde(default)]
    swaps: Vec<String>,
    sets: Vec<PlanSets>,
}

/// One or more sets that are the same.
#[derive(Deserialize)]
struct PlanSets {
    #[serde(default = "one")]
    count: usize,
    #[serde(rename = "type", default)]
    set_type: SetName,
    reps: Option<(i64, i64)>,
    seconds: Option<i64>,
    metres: Option<i64>,
    rest: i64,
}

fn one() -> usize {
    1
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "kebab-case")]
enum SetName {
    #[default]
    Normal,
    WarmUp,
    Drop,
    Failure,
}

fn text(value: String, what: &str, longest: usize) -> Result<String> {
    let value = value.trim().to_string();
    ensure!(
        value.chars().count() <= longest,
        "The {what} is longer than {longest} letters"
    );
    Ok(value)
}

fn needed(value: String, what: &str) -> Result<String> {
    let value = text(value, what, 80)?;
    ensure!(!value.is_empty(), "The {what} is missing");
    Ok(value)
}

impl PlanSets {
    fn planned(self, timed: bool) -> Result<PlannedSet> {
        ensure!((0..=3600).contains(&self.rest), "The rest is not valid");
        for n in [self.seconds, self.metres].into_iter().flatten() {
            ensure!(
                (1..=100_000).contains(&n),
                "A time or distance is not valid"
            );
        }
        if timed {
            ensure!(
                self.reps.is_none() && self.seconds.is_some(),
                "This exercise needs a time"
            );
        } else {
            let (low, high) = self.reps.context("This exercise needs reps")?;
            ensure!(
                1 <= low && low <= high && high <= 1000,
                "The reps are not valid"
            );
            ensure!(
                self.seconds.is_none() && self.metres.is_none(),
                "This exercise is counted in reps"
            );
        }
        Ok(PlannedSet {
            set_type: match self.set_type {
                SetName::Normal => SetType::Normal,
                SetName::WarmUp => SetType::WarmUp,
                SetName::Drop => SetType::Drop,
                SetName::Failure => SetType::Failure,
            },
            target: Values {
                reps: self.reps.map(|(low, _)| low),
                duration_s: self.seconds,
                distance_m: self.metres,
                ..Default::default()
            },
            reps_max: self.reps.filter(|(low, high)| high > low).map(|r| r.1),
            rest_s: self.rest,
        })
    }
}

impl Store {
    /// For plans about to be published: also refuses fields we do not know, which are mostly typos.
    /// The app itself skips them, so that a newer plan with an extra field still opens in it.
    pub fn check_plan(&self, json: &str) -> Result<Plan> {
        let plan = self.read_plan(json)?;
        let mut unknown = Vec::new();
        let _: PlanFile =
            serde_ignored::deserialize(&mut serde_json::Deserializer::from_str(json), |path| {
                unknown.push(path.to_string())
            })?;
        ensure!(unknown.is_empty(), "Unknown fields: {}", unknown.join(", "));
        Ok(plan)
    }

    /// Checks a plan file and shows what it holds. Nothing is saved.
    pub fn read_plan(&self, json: &str) -> Result<Plan> {
        ensure!(json.len() <= MAX_BYTES, "This plan is too large");
        let header: Header = serde_json::from_str(json).context("This plan is not valid")?;
        ensure!(
            header.format <= FORMAT,
            "This plan needs a newer version of the app"
        );
        let file: PlanFile = serde_json::from_str(json).context("This plan is not valid")?;
        ensure!(
            (1..=7).contains(&file.days),
            "The days a week are not valid"
        );
        ensure!(
            (1..=MAX_ROUTINES).contains(&file.routines.len()),
            "A plan has 1 to {MAX_ROUTINES} routines"
        );
        let routines = file
            .routines
            .into_iter()
            .map(|r| self.plan_routine(r))
            .collect::<Result<_>>()?;
        Ok(Plan {
            title: needed(file.title, "title")?,
            about: text(file.about, "description", 500)?,
            author: text(file.author, "author", 80)?,
            place: match file.place {
                PlaceName::Gym => Place::Gym,
                PlaceName::Dumbbells => Place::Dumbbells,
                PlaceName::None => Place::None,
            },
            days: file.days,
            routines,
        })
    }

    fn plan_routine(&self, routine: PlanRoutine) -> Result<Routine> {
        let name = needed(routine.name, "routine name")?;
        ensure!(
            (1..=MAX_EXERCISES).contains(&routine.exercises.len()),
            "{name} needs 1 to {MAX_EXERCISES} exercises"
        );
        let exercises = routine
            .exercises
            .into_iter()
            .map(|e| {
                let id = e.id.clone();
                self.plan_exercise(e)
                    .with_context(|| format!("{name}, {id}"))
            })
            .collect::<Result<_>>()?;
        Ok(Routine {
            id: 0,
            name,
            exercises,
        })
    }

    fn plan_exercise(&self, exercise: PlanExercise) -> Result<RoutineExercise> {
        for id in exercise.swaps.iter().chain([&exercise.id]) {
            // Someone's own exercise means something else, or nothing, on another phone.
            if id.starts_with("custom:") || catalog::get(&self.db, id).is_err() {
                bail!("This app has no exercise called {id}");
            }
        }
        let timed = catalog::get(&self.db, &exercise.id)?.kind.is_timed();
        let count = exercise
            .sets
            .iter()
            .fold(0usize, |total, s| total.saturating_add(s.count));
        ensure!(
            (1..=MAX_SETS).contains(&count) && exercise.sets.iter().all(|s| s.count > 0),
            "An exercise has 1 to {MAX_SETS} sets"
        );
        let mut sets = Vec::with_capacity(count);
        for same in exercise.sets {
            let times = same.count;
            sets.extend(std::iter::repeat_n(same.planned(timed)?, times));
        }
        Ok(RoutineExercise {
            exercise_id: exercise.id,
            notes: text(exercise.notes, "note", 500)?,
            sets,
            alternatives: exercise.swaps,
        })
    }

    /// Adds the routines of a plan after the ones already there: all of them or none.
    pub fn save_plan(&mut self, routines: Vec<Routine>) -> Result<Vec<i64>> {
        let tx = self.db.transaction()?;
        let ids = routines
            .into_iter()
            .map(|r| routines::write(&tx, Routine { id: 0, ..r }))
            .collect::<Result<_>>()?;
        settings::set_welcomed(&tx)?;
        tx.commit()?;
        Ok(ids)
    }
}
