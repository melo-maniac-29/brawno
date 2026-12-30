//! Plans in the app: reading a file into routines, saving them, and writing routines to a file.
use std::collections::{BTreeMap, HashMap};

use anyhow::{ensure, Context};
use fit_plan as file;
use rusqlite::{params, Connection, OptionalExtension};
use serde::{de::IgnoredAny, Deserialize};

use crate::{
    catalog, routines, settings, Kind, NewExercise, Place, Plan, PlannedSet, Result, Routine,
    RoutineExercise, Section, SetType, Store, Values,
};

/// Whether a shipped exercise is timed. None for people's own.
pub(crate) fn shipped(db: &Connection) -> impl Fn(&str) -> Option<bool> + '_ {
    |id| {
        let exercise = catalog::get(db, id).ok()?;
        (!exercise.custom).then(|| exercise.kind.is_timed())
    }
}

/// Adds these as new routines after the others, showing the exercises `read_plan` kept hidden.
/// Run it in a transaction.
pub(crate) fn add(db: &Connection, routines: Vec<Routine>) -> Result<Vec<i64>> {
    routines
        .into_iter()
        .map(|r| {
            for e in &r.exercises {
                for id in e.alternatives.iter().chain([&e.exercise_id]) {
                    db.execute("UPDATE exercises SET hidden = 0 WHERE id = ?1", [id])?;
                }
            }
            routines::write(db, Routine { id: 0, ..r })
        })
        .collect()
}

/// The same, but a routine that is there already, alike in everything, is not added again.
pub(crate) fn add_missing(db: &Connection, list: Vec<Routine>) -> Result<Vec<i64>> {
    list.into_iter()
        .map(|r| {
            let found = routines::all(db)?
                .into_iter()
                .find(|x| x.name == r.name.trim() && x.exercises == r.exercises);
            match found {
                Some(found) => Ok(found.id),
                None => Ok(add(db, vec![r])?[0]),
            }
        })
        .collect()
}

/// The one with this name, or a numbered one of it, with these exercises and these sets.
fn same_as(all: &[Routine], routine: &Routine) -> Option<i64> {
    let work = |r: &Routine| -> Vec<(String, Section, Vec<PlannedSet>)> {
        r.exercises
            .iter()
            .map(|e| (e.exercise_id.clone(), e.section, e.sets.clone()))
            .collect()
    };
    let name = routine.name.trim();
    let numbered = |other: &str| {
        other == name
            || other
                .strip_prefix(name)
                .and_then(|rest| rest.strip_prefix(" (")?.strip_suffix(')'))
                .is_some_and(|number| number.parse::<u32>().is_ok())
    };
    all.iter()
        .find(|r| numbered(&r.name) && work(r) == work(routine))
        .map(|r| r.id)
}

impl Store {
    /// For plans about to be published: also refuses fields we do not know, which are mostly typos.
    pub fn check_plan(&self, json: &str) -> Result<()> {
        file::read_strictly(json, shipped(&self.db)).map(drop)
    }

    /// Checks a plan file and shows what it holds. Its routines are not saved. Exercises the author
    /// made are kept hidden, so they can be looked at; saving a routine with one makes it visible.
    pub fn read_plan(&mut self, json: &str) -> Result<Plan> {
        // Asked first: most backups are larger than a plan may be.
        ensure!(
            !is_backup(json),
            "This is a backup, not a plan. Restore it from Settings."
        );
        let plan = file::read(json, shipped(&self.db))?;
        let week = plan.week_days();
        let tx = self.db.transaction()?;
        let mut ids = HashMap::new();
        for own in plan.exercises {
            let uid = own.id.trim_start_matches(file::OWN);
            let known: Option<String> = tx
                .query_row("SELECT id FROM exercises WHERE uid = ?1", [uid], |r| {
                    r.get(0)
                })
                .optional()?;
            let id = match known {
                Some(id) => id,
                None => {
                    let new = NewExercise {
                        name: own.name,
                        kind: kind_from(own.kind),
                        muscle: own.muscle,
                        clip_id: own.movement,
                    };
                    let id = catalog::create(&tx, new)?.id;
                    tx.execute(
                        "UPDATE exercises SET uid = ?1, hidden = 1 WHERE id = ?2",
                        params![uid, id],
                    )?;
                    id
                }
            };
            ids.insert(own.id, id);
        }
        tx.commit()?;
        let here = |id: String| ids.get(&id).cloned().unwrap_or(id);
        let routines = plan.routines.into_iter().map(|r| {
            let mut routine = Routine {
                id: 0,
                name: r.name,
                exercises: r
                    .exercises
                    .into_iter()
                    .map(|e| RoutineExercise {
                        exercise_id: here(e.id),
                        section: part_from(e.part),
                        notes: e.notes,
                        sets: e.sets.iter().flat_map(planned).collect(),
                        alternatives: e.swaps.into_iter().map(here).collect(),
                    })
                    .collect(),
            };
            routines::in_parts(&mut routine);
            routine
        });
        Ok(Plan {
            routines: routines.collect(),
            title: plan.title,
            about: plan.about,
            author: plan.author,
            place: match plan.place {
                file::Place::Gym => Place::Gym,
                file::Place::Dumbbells => Place::Dumbbells,
                file::Place::None => Place::None,
            },
            days: plan.days,
            week,
        })
    }

    /// The id of the saved routine with this name, these exercises and these sets, adding it if
    /// there is none: as "Chest (2)" and so on when the name is taken. So a one-day workout done
    /// again is not listed twice, and Start never uses other numbers than the plan's.
    pub fn keep_routine(&mut self, routine: Routine) -> Result<i64> {
        let tx = self.db.transaction()?;
        let name = routine.name.trim().to_string();
        let all = routines::all(&tx)?;
        let id = match same_as(&all, &routine) {
            Some(found) => found,
            None => {
                let taken = |name: &str| all.iter().any(|r| r.name == name);
                let free = if name.is_empty() || !taken(&name) {
                    name.clone()
                } else {
                    (2..)
                        .map(|n| format!("{name} ({n})"))
                        .find(|n| !taken(n))
                        .context("No name is free")?
                };
                add(
                    &tx,
                    vec![Routine {
                        name: free,
                        ..routine.clone()
                    }],
                )?[0]
            }
        };
        settings::set_welcomed(&tx)?;
        tx.commit()?;
        Ok(id)
    }

    /// The saved routine [`Self::keep_routine`] would give back for this one, if there is one.
    pub fn saved_routine(&self, routine: &Routine) -> Result<Option<i64>> {
        Ok(same_as(&routines::all(&self.db)?, routine))
    }

    /// Writes a plan file. Weights stay out of it. The ids and days of `plan` do not have to be
    /// saved anywhere; empty routines are refused, like anything the file could not hold.
    pub fn write_plan(&self, plan: Plan) -> Result<String> {
        let mut own = BTreeMap::new();
        let mut there = |id: String| -> Result<String> {
            let exercise = catalog::get(&self.db, &id)?;
            if !exercise.custom {
                return Ok(id);
            }
            let uid: String =
                self.db
                    .query_row("SELECT uid FROM exercises WHERE id = ?1", [&id], |r| {
                        r.get(0)
                    })?;
            let name = format!("{}{uid}", file::OWN);
            own.insert(
                name.clone(),
                file::OwnExercise {
                    id: name.clone(),
                    name: exercise.name,
                    kind: kind_to(exercise.kind),
                    muscle: exercise
                        .muscles
                        .first()
                        .context("That exercise has no muscle")?
                        .name
                        .clone(),
                    movement: exercise.clip_id,
                },
            );
            Ok(name)
        };
        let mut routines = Vec::new();
        for r in plan.routines {
            let mut exercises = Vec::new();
            for e in r.exercises {
                let timed = catalog::get(&self.db, &e.exercise_id)?.kind.is_timed();
                exercises.push(file::Exercise {
                    id: there(e.exercise_id)?,
                    part: part_to(e.section),
                    notes: e.notes,
                    swaps: e
                        .alternatives
                        .into_iter()
                        .map(&mut there)
                        .collect::<Result<_>>()?,
                    sets: joined(&e.sets, timed),
                });
            }
            routines.push(file::Routine {
                name: r.name,
                exercises,
            });
        }
        // A week that leaves a routine out cannot be written. Such a week was spread from the
        // days, and reading spreads it the same way.
        let whole = (0..routines.len() as u32).all(|i| plan.week.contains(&Some(i)));
        let plan = file::Plan {
            format: file::FORMAT,
            title: plan.title,
            about: plan.about,
            author: plan.author,
            place: match plan.place {
                Place::Gym => file::Place::Gym,
                Place::Dumbbells => file::Place::Dumbbells,
                Place::None => file::Place::None,
            },
            days: plan.days,
            week: (whole && !plan.week.is_empty()).then_some(plan.week),
            exercises: own.into_values().collect(),
            routines,
        };
        file::write(plan, shipped(&self.db))
    }
}

/// Whether the text is a backup file (docs/backup-format.md), which is easily picked by mistake.
fn is_backup(json: &str) -> bool {
    #[derive(Deserialize)]
    struct Top {
        made_ms: Option<IgnoredAny>,
        workouts: Option<IgnoredAny>,
    }
    json.trim_start().starts_with('{')
        && serde_json::from_str::<Top>(json)
            .is_ok_and(|top| top.made_ms.is_some() && top.workouts.is_some())
}

fn planned(same: &file::Sets) -> impl Iterator<Item = PlannedSet> {
    let set = PlannedSet {
        set_type: set_type_from(same.set_type),
        target: Values {
            reps: same.reps.map(|(low, _)| low),
            duration_s: same.seconds,
            distance_m: same.metres,
            ..Default::default()
        },
        reps_max: same.reps.filter(|(low, high)| high > low).map(|r| r.1),
        rest_s: same.rest,
    };
    std::iter::repeat_n(set, same.count)
}

/// Equal neighbours become one entry. A target of zero means nothing was asked for.
fn joined(sets: &[PlannedSet], timed: bool) -> Vec<file::Sets> {
    let mut all: Vec<file::Sets> = Vec::new();
    for set in sets {
        let some = |n: Option<i64>| n.filter(|&n| n > 0);
        let next = file::Sets {
            count: 1,
            set_type: set_type_to(set.set_type),
            reps: some(set.target.reps)
                .filter(|_| !timed)
                .map(|low| (low, set.reps_max.unwrap_or(low).max(low))),
            seconds: some(set.target.duration_s).filter(|_| timed),
            metres: some(set.target.distance_m).filter(|_| timed),
            rest: set.rest_s,
        };
        match all.last_mut() {
            Some(last)
                if (file::Sets {
                    count: 1,
                    ..last.clone()
                }) == next =>
            {
                last.count += 1
            }
            _ => all.push(next),
        }
    }
    all
}

pub(crate) fn part_from(part: file::Part) -> Section {
    match part {
        file::Part::WarmUp => Section::WarmUp,
        file::Part::Workout => Section::Workout,
        file::Part::Stretch => Section::Stretch,
    }
}

pub(crate) fn part_to(part: Section) -> file::Part {
    match part {
        Section::WarmUp => file::Part::WarmUp,
        Section::Workout => file::Part::Workout,
        Section::Stretch => file::Part::Stretch,
    }
}

pub(crate) fn set_type_from(set_type: file::SetType) -> SetType {
    match set_type {
        file::SetType::Normal => SetType::Normal,
        file::SetType::WarmUp => SetType::WarmUp,
        file::SetType::Drop => SetType::Drop,
        file::SetType::Failure => SetType::Failure,
    }
}

pub(crate) fn set_type_to(set_type: SetType) -> file::SetType {
    match set_type {
        SetType::Normal => file::SetType::Normal,
        SetType::WarmUp => file::SetType::WarmUp,
        SetType::Drop => file::SetType::Drop,
        SetType::Failure => file::SetType::Failure,
    }
}

pub(crate) fn kind_from(kind: file::Kind) -> Kind {
    match kind {
        file::Kind::WeightReps => Kind::WeightReps,
        file::Kind::BodyweightReps => Kind::BodyweightReps,
        file::Kind::BodyweightAdded => Kind::BodyweightAdded,
        file::Kind::BodyweightAssisted => Kind::BodyweightAssisted,
        file::Kind::Duration => Kind::Duration,
        file::Kind::DistanceDuration => Kind::DistanceDuration,
    }
}

pub(crate) fn kind_to(kind: Kind) -> file::Kind {
    match kind {
        Kind::WeightReps => file::Kind::WeightReps,
        Kind::BodyweightReps => file::Kind::BodyweightReps,
        Kind::BodyweightAdded => file::Kind::BodyweightAdded,
        Kind::BodyweightAssisted => file::Kind::BodyweightAssisted,
        Kind::Duration => file::Kind::Duration,
        Kind::DistanceDuration => file::Kind::DistanceDuration,
    }
}
