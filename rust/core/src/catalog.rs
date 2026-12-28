//! Exercises: the shipped catalogue and the user's own.
use std::collections::HashMap;

use anyhow::{bail, ensure, Context};
use rusqlite::{params, Connection, OptionalExtension, Row};
use serde::Deserialize;

use crate::db::{from_json, to_json};
use crate::{routines, Exercise, Kind, Mistake, MuscleShare, NewExercise, Result, Store};

/// One entry of the shipped catalogue; fields we do not use are ignored.
#[derive(Deserialize)]
struct CatalogEntry {
    id: String,
    name: String,
    muscles: Vec<MuscleShare>,
    mistakes: Vec<Mistake>,
}

const COLUMNS: &str = "id, name, kind, muscles, mistakes, clip_id, custom";

/// The filter group a muscle is listed under. Neck has none.
fn group_of(muscle: &str) -> Option<&'static str> {
    Some(match muscle {
        "Chest" => "Chest",
        "Lats" | "Upper Back" | "Lower Back" | "Traps" => "Back",
        "Quads" | "Glutes" | "Hamstrings" | "Calves" | "Adductors" | "Abductors"
        | "Hip Flexors" | "Tibialis" => "Legs",
        "Front Delts" | "Side Delts" | "Rear Delts" => "Shoulders",
        "Biceps" | "Triceps" | "Forearms" => "Arms",
        "Core" | "Obliques" => "Core",
        _ => return None,
    })
}

/// An exercise is filed under its largest-share muscle; the first one wins a tie.
fn main_group(muscles: &[MuscleShare]) -> Option<&'static str> {
    let main = muscles
        .iter()
        .reduce(|best, m| if m.share > best.share { m } else { best });
    main.and_then(|m| group_of(&m.name))
}

type RawExercise = (String, String, String, String, String, Option<String>, bool);

fn raw(r: &Row) -> rusqlite::Result<RawExercise> {
    Ok((
        r.get(0)?,
        r.get(1)?,
        r.get(2)?,
        r.get(3)?,
        r.get(4)?,
        r.get(5)?,
        r.get(6)?,
    ))
}

fn parse((id, name, kind, muscles, mistakes, clip_id, custom): RawExercise) -> Result<Exercise> {
    Ok(Exercise {
        id,
        name,
        kind: from_json(&kind)?,
        muscles: from_json(&muscles)?,
        mistakes: from_json(&mistakes)?,
        clip_id,
        custom,
    })
}

/// Looks up one exercise, hidden or not.
pub(crate) fn get(db: &Connection, id: &str) -> Result<Exercise> {
    let sql = format!("SELECT {COLUMNS} FROM exercises WHERE id = ?1");
    let found = db.query_row(&sql, [id], raw).optional()?;
    parse(found.context("That exercise does not exist")?)
}

fn is_used(db: &Connection, id: &str) -> Result<bool> {
    let in_routine = routines::all(db)?
        .iter()
        .flat_map(|r| &r.exercises)
        .any(|e| e.exercise_id == id || e.alternatives.iter().any(|a| a == id));
    let in_workout: bool = db.query_row(
        "SELECT EXISTS (SELECT 1 FROM workout_exercises
         WHERE exercise_id = ?1 OR planned_exercise_id = ?1
            OR EXISTS (SELECT 1 FROM json_each(alternatives) WHERE value = ?1))",
        [id],
        |r| r.get(0),
    )?;
    Ok(in_routine || in_workout)
}

impl Store {
    /// Adds and refreshes the shipped exercises. Safe to run at every start.
    pub fn sync_catalog(&mut self, catalog_json: &str, kinds_json: &str) -> Result<()> {
        let entries: Vec<CatalogEntry> =
            serde_json::from_str(catalog_json).context("The exercise catalogue is not valid")?;
        let mut kinds: HashMap<String, Kind> =
            serde_json::from_str(kinds_json).context("The exercise kinds file is not valid")?;
        let tx = self.db.transaction()?;
        for e in entries {
            let kind = kinds.remove(&e.id).unwrap_or(Kind::WeightReps);
            tx.execute(
                "INSERT INTO exercises (id, name, kind, muscle_group, muscles, mistakes, clip_id, custom)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?1, 0)
                 ON CONFLICT (id) DO UPDATE SET name = ?2, kind = ?3, muscle_group = ?4,
                     muscles = ?5, mistakes = ?6, clip_id = ?1",
                params![
                    e.id,
                    e.name,
                    to_json(&kind)?,
                    main_group(&e.muscles),
                    to_json(&e.muscles)?,
                    to_json(&e.mistakes)?,
                ],
            )?;
        }
        // A kind for an id that is not there is a typo that would silently do nothing.
        if let Some(id) = kinds.keys().next() {
            bail!("The kinds file names an unknown exercise: {id}");
        }
        tx.commit()?;
        Ok(())
    }

    /// Visible exercises containing every search word, ordered by name.
    pub fn exercises(&self, search: &str, group: Option<&str>) -> Result<Vec<Exercise>> {
        let sql = format!(
            "SELECT {COLUMNS} FROM exercises WHERE hidden = 0 AND (?1 IS NULL OR muscle_group = ?1)"
        );
        let words: Vec<String> = search.split_whitespace().map(str::to_lowercase).collect();
        let mut statement = self.db.prepare(&sql)?;
        let mut found = Vec::new();
        for row in statement.query_map([group], raw)? {
            let row = row?;
            let name = row.1.to_lowercase();
            if words.iter().all(|w| name.contains(w)) {
                found.push(parse(row)?);
            }
        }
        found.sort_by_cached_key(|e| e.name.to_lowercase());
        Ok(found)
    }

    pub fn exercise(&self, id: &str) -> Result<Exercise> {
        get(&self.db, id)
    }

    pub fn create_exercise(&mut self, new: NewExercise) -> Result<Exercise> {
        let name = new.name.trim();
        ensure!(!name.is_empty(), "Give the exercise a name");
        ensure!(
            group_of(&new.muscle).is_some() || new.muscle == "Neck",
            "Unknown muscle: {}",
            new.muscle
        );
        let muscles = [MuscleShare {
            name: new.muscle.clone(),
            share: 1.0,
        }];
        let tx = self.db.transaction()?;
        if let Some(clip) = &new.clip_id {
            get(&tx, clip)?;
        }
        tx.execute(
            "INSERT INTO exercises (id, name, kind, muscle_group, muscles, mistakes, clip_id, custom)
             VALUES ('', ?1, ?2, ?3, ?4, '[]', ?5, 1)",
            params![
                name,
                to_json(&new.kind)?,
                main_group(&muscles),
                to_json(&muscles)?,
                new.clip_id,
            ],
        )?;
        // The row number is never reused, so neither is the id.
        let id = format!("custom:{}", tx.last_insert_rowid());
        tx.execute(
            "UPDATE exercises SET id = ?1 WHERE n = ?2",
            params![id, tx.last_insert_rowid()],
        )?;
        let exercise = get(&tx, &id)?;
        tx.commit()?;
        Ok(exercise)
    }

    /// Hides rather than deletes an exercise that anything still refers to.
    pub fn delete_exercise(&mut self, id: &str) -> Result<()> {
        let tx = self.db.transaction()?;
        ensure!(
            get(&tx, id)?.custom,
            "Only your own exercises can be deleted"
        );
        let sql = if is_used(&tx, id)? {
            "UPDATE exercises SET hidden = 1 WHERE id = ?1"
        } else {
            "DELETE FROM exercises WHERE id = ?1"
        };
        tx.execute(sql, [id])?;
        tx.commit()?;
        Ok(())
    }
}
