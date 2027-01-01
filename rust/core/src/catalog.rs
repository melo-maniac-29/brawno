//! Exercises: the shipped catalogue and the user's own.
use std::cmp::Reverse;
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
    #[serde(default)]
    equipment: Vec<String>,
    muscles: Vec<MuscleShare>,
    mistakes: Vec<Mistake>,
}

const COLUMNS: &str = "id, name, kind, muscles, mistakes, clip_id, custom, equipment";

/// Cardio that is timed or counted, balance moves and mobility moves. Stretches are told by name.
const NOT_STRENGTH: &[&str] = &[
    // Cardio.
    "battle-ropes",
    "high-knees-running",
    "jump-rope",
    "jumping-jack",
    "marching-on-the-spot",
    "shadow-boxing",
    "stair-climber",
    // Balance.
    "single-leg-balance",
    "single-leg-balance-reach",
    // Mobility.
    "90-90-hip-switches",
    "arm-circles-front-back",
    "band-shoulder-dislocates",
    "bodyweight-squat-to-stand",
    "broomstick-pass-throughs",
    "cat-camel",
    "childs-pose",
    "frog-rock-backs",
    "goblet-squat-prying-hold",
    "half-kneeling-hip-flexor-rock",
    "hip-circles",
    "hip-hinge-drill",
    "knees-to-chest",
    "leg-swings-front-to-back",
    "open-book-rotation",
    "pilates-mermaid",
    "prone-press-up-spinal-extension",
    "quadruped-thoracic-rotation",
    "seated-ankle-circles",
    "seated-hip-rotation-range-test",
    "seated-thoracic-extension-chest-opener",
    "thoracic-extension-over-foam-roller",
    "walking-knee-hugs",
    // Mobility drills and range tests.
    "romanian-deadlift-hamstring-sweeps",
    "knee-to-wall-ankle-dorsiflexion-test",
    "thomas-test-hip-extension",
    "supine-overhead-shoulder-flexion-test",
    "knee-flexion-extension-range-of-motion",
    "banded-ankle-dorsiflexion-mobilization",
];

/// Whether sets of the exercise count towards what a muscle was trained. Cardio over a distance
/// does not, though carries and sleds do; nor do [`NOT_STRENGTH`] and stretches.
pub fn is_strength(id: &str, kind: Kind) -> bool {
    if kind == Kind::DistanceDuration {
        return id.contains("carry") || id.starts_with("sled");
    }
    !id.contains("stretch") && !NOT_STRENGTH.contains(&id)
}

/// The filter group a muscle is listed under. Neck has none.
pub(crate) fn group_of(muscle: &str) -> Option<&'static str> {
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

/// The one with the largest share; the first one wins a tie.
pub(crate) fn main_muscle(muscles: &[MuscleShare]) -> Option<&str> {
    let main = muscles
        .iter()
        .reduce(|best, m| if m.share > best.share { m } else { best });
    main.map(|m| m.name.as_str())
}

/// An exercise is filed under its main muscle.
fn main_group(muscles: &[MuscleShare]) -> Option<&'static str> {
    main_muscle(muscles).and_then(group_of)
}

type RawExercise = (
    String,
    String,
    String,
    String,
    String,
    Option<String>,
    bool,
    String,
);

fn raw(r: &Row) -> rusqlite::Result<RawExercise> {
    Ok((
        r.get(0)?,
        r.get(1)?,
        r.get(2)?,
        r.get(3)?,
        r.get(4)?,
        r.get(5)?,
        r.get(6)?,
        r.get(7)?,
    ))
}

fn parse(
    (id, name, kind, muscles, mistakes, clip_id, custom, equipment): RawExercise,
) -> Result<Exercise> {
    Ok(Exercise {
        id,
        name,
        kind: from_json(&kind)?,
        equipment: from_json(&equipment)?,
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

/// Adds an exercise someone made. Run it in a transaction: it takes two steps.
pub(crate) fn create(db: &Connection, new: NewExercise) -> Result<Exercise> {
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
    if let Some(clip) = &new.clip_id {
        get(db, clip)?;
    }
    db.execute(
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
    let id = format!("custom:{}", db.last_insert_rowid());
    db.execute(
        "UPDATE exercises SET id = ?1 WHERE n = ?2",
        params![id, db.last_insert_rowid()],
    )?;
    let exercise = get(db, &id)?;
    Ok(exercise)
}

impl Store {
    /// Adds and refreshes the shipped exercises. Safe to run at every start.
    /// `common_json` lists the exercises most people look for, best known first.
    pub fn sync_catalog(
        &mut self,
        catalog_json: &str,
        kinds_json: &str,
        common_json: &str,
    ) -> Result<()> {
        let entries: Vec<CatalogEntry> =
            serde_json::from_str(catalog_json).context("The exercise catalogue is not valid")?;
        let mut kinds: HashMap<String, Kind> =
            serde_json::from_str(kinds_json).context("The exercise kinds file is not valid")?;
        let mut common: Vec<Option<String>> =
            serde_json::from_str(common_json).context("The common exercises file is not valid")?;
        let tx = self.db.transaction()?;
        // Most starts bring the catalogue that is already here. Then nothing is tried: even an insert
        // that finds its row there would write the table's next row number.
        let mut put = tx.prepare(
            "INSERT INTO exercises (id, name, kind, muscle_group, muscles, mistakes, clip_id, common, custom, equipment)
             SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?1, ?7, 0, ?8
             WHERE NOT EXISTS (SELECT 1 FROM exercises WHERE id = ?1 AND name IS ?2 AND kind IS ?3
                 AND muscle_group IS ?4 AND muscles IS ?5 AND mistakes IS ?6 AND clip_id IS ?1
                 AND common IS ?7 AND equipment IS ?8)
             ON CONFLICT (id) DO UPDATE SET name = ?2, kind = ?3, muscle_group = ?4,
                 muscles = ?5, mistakes = ?6, clip_id = ?1, common = ?7, equipment = ?8",
        )?;
        for e in entries {
            let place = common.iter().position(|id| id.as_ref() == Some(&e.id));
            if let Some(place) = place {
                common[place] = None;
            }
            let kind = kinds.remove(&e.id).unwrap_or(Kind::WeightReps);
            put.execute(params![
                e.id,
                e.name,
                to_json(&kind)?,
                main_group(&e.muscles),
                to_json(&e.muscles)?,
                to_json(&e.mistakes)?,
                place.map(|p| p as i64),
                to_json(&e.equipment)?,
            ])?;
        }
        drop(put);
        // An id that is not there is a typo that would silently do nothing.
        if let Some(id) = kinds.keys().chain(common.iter().flatten()).next() {
            bail!("An unknown exercise is named: {id}");
        }
        tx.commit()?;
        Ok(())
    }

    /// Visible exercises containing every search word: the ones done most, then the well known, then
    /// the rest by name.
    pub fn exercises(&self, search: &str, group: Option<&str>) -> Result<Vec<Exercise>> {
        let sql = format!(
            "SELECT {COLUMNS}, ifnull(common, 1000000) FROM exercises WHERE hidden = 0 AND (?1 IS NULL OR muscle_group = ?1)"
        );
        let words: Vec<String> = search.split_whitespace().map(str::to_lowercase).collect();
        let uses: HashMap<String, i64> = self
            .db
            .prepare(
                "SELECT exercise_id, count(*) FROM workout_exercises e
                 WHERE EXISTS (SELECT 1 FROM workout_sets s WHERE s.workout_exercise_id = e.id)
                     OR NOT skipped
                 GROUP BY exercise_id",
            )?
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<rusqlite::Result<_>>()?;
        let mut statement = self.db.prepare(&sql)?;
        let mut found = Vec::new();
        for row in statement.query_map([group], |r| Ok((raw(r)?, r.get::<_, i64>(8)?)))? {
            let (row, common) = row?;
            let name = row.1.to_lowercase();
            if words.iter().all(|w| name.contains(w)) {
                let done = uses.get(&row.0).copied().unwrap_or(0);
                found.push(((Reverse(done), common, name), parse(row)?));
            }
        }
        found.sort_by(|a, b| a.0.cmp(&b.0));
        Ok(found.into_iter().map(|(_, exercise)| exercise).collect())
    }

    /// Visible exercises by latest finished workout, breaking ties by exercise id.
    pub fn recent_exercise_ids(&self, limit: u32) -> Result<Vec<String>> {
        let mut query = self.db.prepare(
            "SELECT e.exercise_id FROM workout_exercises e
             JOIN workouts w ON w.id = e.workout_id
             JOIN exercises x ON x.id = e.exercise_id
             WHERE w.ended_ms IS NOT NULL AND x.hidden = 0
               AND EXISTS (SELECT 1 FROM workout_sets s
                           WHERE s.workout_exercise_id = e.id AND s.done_at_ms IS NOT NULL)
             GROUP BY e.exercise_id ORDER BY max(w.ended_ms) DESC, e.exercise_id LIMIT ?1",
        )?;
        let rows = query.query_map([limit], |r| r.get(0))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// The well known exercises that are shown, the best known first.
    pub(crate) fn common_ids(&self) -> Result<Vec<String>> {
        let mut query = self.db.prepare(
            "SELECT id FROM exercises WHERE common IS NOT NULL AND hidden = 0 ORDER BY common",
        )?;
        let rows = query.query_map([], |r| r.get(0))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn exercise(&self, id: &str) -> Result<Exercise> {
        get(&self.db, id)
    }

    pub fn create_exercise(&mut self, new: NewExercise) -> Result<Exercise> {
        let tx = self.db.transaction()?;
        let exercise = create(&tx, new)?;
        tx.commit()?;
        Ok(exercise)
    }

    /// Drops those of `ids` that were only noted while reading someone's plan: hidden ones of
    /// someone's making that nothing refers to.
    pub fn forget_unseen(&mut self, ids: &[String]) -> Result<()> {
        let tx = self.db.transaction()?;
        for id in ids {
            let unseen: bool = tx.query_row(
                "SELECT EXISTS (SELECT 1 FROM exercises WHERE id = ?1 AND custom = 1 AND hidden = 1)",
                [id],
                |r| r.get(0),
            )?;
            if unseen && !is_used(&tx, id)? {
                tx.execute("DELETE FROM exercises WHERE id = ?1", [id])?;
            }
        }
        tx.commit()?;
        Ok(())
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
