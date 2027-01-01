//! A workout as stored, including the links back to its plan that the app never sees.
//! It is loaded whole, changed in memory and written whole, inside one transaction.
use std::collections::hash_map::Entry;
use std::collections::HashMap;

use anyhow::Context;
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};

use crate::db::{from_json, to_json};
use crate::offer::{self, LastTime};
use crate::{
    catalog, history, records, workout, Hold, Rest, Result, Routine, Section, SetType, Values,
    Workout, WorkoutExercise, WorkoutSet,
};

/// The text in the `plan` column: the routine, and whether the day is a lighter one. A plan saved
/// before there were lighter days has no word about it.
#[derive(Serialize, Deserialize)]
struct Kept<P = Routine> {
    #[serde(flatten)]
    plan: P,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    lighter: bool,
}

/// The text in the `rest` column: a rest, or the time being held. A rest is written as it always
/// was.
#[derive(Serialize, Deserialize)]
#[serde(untagged)]
enum Clock {
    Rest(Rest),
    Hold(Hold),
}

pub(crate) struct State {
    pub id: i64,
    pub routine_id: Option<i64>,
    /// The routine as it was when the workout started.
    pub plan: Option<Routine>,
    /// Less to lift today, after a break. Kept with the plan.
    pub lighter: bool,
    pub name: String,
    pub notes: String,
    pub started_ms: i64,
    pub ended_ms: Option<i64>,
    pub current_set: Option<i64>,
    pub rest: Option<Rest>,
    pub hold: Option<Hold>,
    pub rows: Vec<ExerciseRow>,
    new_ids: i64,
}

#[derive(Clone)]
pub(crate) struct ExerciseRow {
    pub id: i64,
    /// Rows sharing a slot stand for one planned exercise (a swap part-way splits it).
    pub slot: i64,
    pub exercise_id: String,
    pub planned_exercise_id: String,
    pub plan_index: Option<usize>,
    pub notes: String,
    pub alternatives: Vec<String>,
    pub section: Section,
    pub skipped: bool,
    pub sets: Vec<SetRow>,
}

#[derive(Clone)]
pub(crate) struct SetRow {
    pub id: i64,
    pub set_type: SetType,
    pub values: Values,
    pub rest_s: i64,
    pub done_at_ms: Option<i64>,
    pub plan_set: Option<usize>,
}

impl ExerciseRow {
    /// The empty row a finished workout keeps of a workout part nothing was done of.
    pub fn is_mark(&self) -> bool {
        self.skipped && self.sets.is_empty()
    }
}

impl State {
    pub fn new(name: String, started_ms: i64) -> State {
        State {
            id: 0,
            routine_id: None,
            plan: None,
            lighter: false,
            name,
            notes: String::new(),
            started_ms,
            ended_ms: None,
            current_set: None,
            rest: None,
            hold: None,
            rows: Vec::new(),
            new_ids: 0,
        }
    }

    /// A stand-in (negative) id for a row or set that `save` has yet to insert.
    pub fn new_id(&mut self) -> i64 {
        self.new_ids -= 1;
        self.new_ids
    }

    pub fn sets(&self) -> impl Iterator<Item = &SetRow> {
        self.rows.iter().flat_map(|r| &r.sets)
    }

    pub fn active_id(db: &Connection) -> Result<Option<i64>> {
        Ok(db
            .query_row("SELECT id FROM workouts WHERE ended_ms IS NULL", [], |r| {
                r.get(0)
            })
            .optional()?)
    }

    pub fn active(db: &Connection) -> Result<State> {
        let id = State::active_id(db)?.context("No workout is running")?;
        State::load(db, id)
    }

    pub fn load(db: &Connection, id: i64) -> Result<State> {
        let sql = "SELECT routine_id, plan, name, notes, started_ms, ended_ms, current_set, rest
                   FROM workouts WHERE id = ?1";
        let (mut state, plan, rest) = db
            .query_row(sql, [id], |r| {
                let mut state = State::new(r.get(2)?, r.get(4)?);
                state.id = id;
                state.routine_id = r.get(0)?;
                state.notes = r.get(3)?;
                state.ended_ms = r.get(5)?;
                state.current_set = r.get(6)?;
                Ok((
                    state,
                    r.get::<_, Option<String>>(1)?,
                    r.get::<_, Option<String>>(7)?,
                ))
            })
            .optional()?
            .context("That workout does not exist")?;
        if let Some(kept) = plan.map(|p| from_json::<Kept>(&p)).transpose()? {
            state.plan = Some(kept.plan);
            state.lighter = kept.lighter;
        }
        match rest.map(|r| from_json(&r)).transpose()? {
            Some(Clock::Rest(rest)) => state.rest = Some(rest),
            Some(Clock::Hold(hold)) => state.hold = Some(hold),
            None => {}
        }
        state.rows = load_rows(db, id)?;
        Ok(state)
    }

    /// Writes everything and gives new rows their real ids.
    pub fn save(&mut self, db: &Connection) -> Result<()> {
        let lighter = self.lighter;
        let plan = self.plan.as_ref();
        let plan = plan.map(|plan| to_json(&Kept { plan, lighter }));
        let plan = plan.transpose()?;
        if self.id == 0 {
            db.execute(
                "INSERT INTO workouts (routine_id, plan, name, notes, started_ms, ended_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    self.routine_id,
                    plan,
                    self.name,
                    self.notes,
                    self.started_ms,
                    self.ended_ms
                ],
            )?;
            self.id = db.last_insert_rowid();
        }
        db.execute(
            "DELETE FROM workout_exercises WHERE workout_id = ?1",
            [self.id],
        )?;
        let real_ids = self.insert_rows(db)?;
        if let Some(current) = self.current_set {
            self.current_set = Some(*real_ids.get(&current).unwrap_or(&current));
        }
        db.execute(
            "UPDATE workouts SET name = ?2, notes = ?3, started_ms = ?4, ended_ms = ?5,
                 current_set = ?6, rest = ?7 WHERE id = ?1",
            params![
                self.id,
                self.name,
                self.notes,
                self.started_ms,
                self.ended_ms,
                self.current_set,
                {
                    let rest = self.rest.map(Clock::Rest);
                    let clock = rest.or(self.hold.map(Clock::Hold));
                    clock.as_ref().map(to_json).transpose()?
                },
            ],
        )?;
        Ok(())
    }

    /// Returns the real id of every set that had a stand-in one.
    fn insert_rows(&mut self, db: &Connection) -> Result<HashMap<i64, i64>> {
        let mut real_ids = HashMap::new();
        let mut row_insert = db.prepare_cached(
            "INSERT INTO workout_exercises (id, workout_id, position, slot, exercise_id,
                 planned_exercise_id, plan_index, notes, alternatives, section, skipped)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
        )?;
        let mut set_insert = db.prepare_cached(
            "INSERT INTO workout_sets (id, workout_exercise_id, position, set_type, weight_grams,
                 reps, duration_s, distance_m, rest_s, done_at_ms, plan_set)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
        )?;
        for (position, row) in self.rows.iter_mut().enumerate() {
            row_insert.execute(params![
                (row.id > 0).then_some(row.id),
                self.id,
                position as i64,
                row.slot,
                row.exercise_id,
                row.planned_exercise_id,
                row.plan_index.map(|i| i as i64),
                row.notes,
                to_json(&row.alternatives)?,
                to_json(&row.section)?,
                row.skipped,
            ])?;
            row.id = db.last_insert_rowid();
            for (position, set) in row.sets.iter_mut().enumerate() {
                set_insert.execute(params![
                    (set.id > 0).then_some(set.id),
                    row.id,
                    position as i64,
                    to_json(&set.set_type)?,
                    set.values.weight_grams,
                    set.values.reps,
                    set.values.duration_s,
                    set.values.distance_m,
                    set.rest_s,
                    set.done_at_ms,
                    set.plan_set.map(|i| i as i64),
                ])?;
                if set.id <= 0 {
                    real_ids.insert(set.id, db.last_insert_rowid());
                    set.id = db.last_insert_rowid();
                }
            }
        }
        Ok(real_ids)
    }

    fn last_note(&self, db: &Connection, row: &ExerciseRow) -> Result<Option<String>> {
        let planned = (self.plan.iter())
            .flat_map(|plan| row.plan_index.and_then(|i| plan.exercises.get(i)))
            .map(|e| e.notes.as_str())
            .next()
            .unwrap_or_default();
        if self.ended_ms.is_some() || !row.notes.is_empty() && row.notes != planned {
            return Ok(None);
        }
        history::last_note(db, &row.exercise_id)
    }

    /// What the app sees. "Last time" is only looked up while the workout is running.
    pub fn view(&self, db: &Connection) -> Result<Workout> {
        // Per exercise: last time's sets, and the kinds of today's sets before this row.
        let mut seen: HashMap<(&str, bool), (LastTime, Vec<SetType>)> = HashMap::new();
        let mut exercises = Vec::new();
        for row in self.rows.iter().filter(|r| !r.is_mark()) {
            let key = (row.exercise_id.as_str(), row.section == Section::Workout);
            let (last, before) = match seen.entry(key) {
                Entry::Occupied(found) => found.into_mut(),
                Entry::Vacant(empty) => {
                    let last = match self.ended_ms {
                        None => history::last_time(db, &row.exercise_id, row.section)?,
                        Some(_) => LastTime::default(),
                    };
                    empty.insert((last, Vec::new()))
                }
            };
            let sets: Vec<WorkoutSet> = row
                .sets
                .iter()
                .map(|set| {
                    let place = offer::place(before, set.set_type);
                    before.push(set.set_type);
                    WorkoutSet {
                        id: set.id,
                        set_type: set.set_type,
                        values: set.values.clone(),
                        previous: last.same(set.set_type, place).cloned(),
                        rest_s: set.rest_s,
                        done_at_ms: set.done_at_ms,
                        records: Vec::new(),
                    }
                })
                .collect();
            let exercise = catalog::get(db, &row.exercise_id)?;
            // Said only while the next weight is in fact what a set holds.
            let step_up = workout::step_up(db, self, row, exercise.kind, last)?.filter(|step| {
                let next = Some(step.last_weight_grams + step.step_grams);
                sets.iter()
                    .any(|s| offer::is_working(s.set_type) && s.values.weight_grams == next)
            });
            let ask_feel = workout::first_weight(row, exercise.kind, last).is_some();
            exercises.push(WorkoutExercise {
                id: row.id,
                exercise,
                section: row.section,
                skipped: row.skipped,
                notes: row.notes.clone(),
                last_note: self.last_note(db, row)?,
                sets,
                alternatives: row.alternatives.clone(),
                step_up,
                ask_feel,
            });
        }
        records::mark(db, self.id, self.started_ms, &mut exercises)?;
        Ok(Workout {
            id: self.id,
            name: self.name.clone(),
            started_ms: self.started_ms,
            ended_ms: self.ended_ms,
            notes: self.notes.clone(),
            exercises,
            current_set: self.current_set,
            rest: self.rest,
            hold: self.hold,
        })
    }
}

fn load_rows(db: &Connection, workout_id: i64) -> Result<Vec<ExerciseRow>> {
    let mut statement = db.prepare_cached(
        "SELECT id, slot, exercise_id, planned_exercise_id, plan_index, notes, alternatives, section,
             skipped
         FROM workout_exercises WHERE workout_id = ?1 ORDER BY position",
    )?;
    let found = statement.query_map([workout_id], |r| {
        let row = ExerciseRow {
            id: r.get(0)?,
            slot: r.get(1)?,
            exercise_id: r.get(2)?,
            planned_exercise_id: r.get(3)?,
            plan_index: r.get::<_, Option<i64>>(4)?.map(|i| i as usize),
            notes: r.get(5)?,
            alternatives: Vec::new(),
            section: Section::Workout,
            skipped: r.get(8)?,
            sets: Vec::new(),
        };
        Ok((row, r.get::<_, String>(6)?, r.get::<_, String>(7)?))
    })?;
    let mut rows = Vec::new();
    for item in found {
        let (mut row, alternatives, part) = item?;
        row.alternatives = from_json(&alternatives)?;
        row.section = from_json(&part)?;
        row.sets = load_sets(db, row.id)?;
        rows.push(row);
    }
    Ok(rows)
}

fn load_sets(db: &Connection, row_id: i64) -> Result<Vec<SetRow>> {
    let mut statement = db.prepare_cached(
        "SELECT id, weight_grams, reps, duration_s, distance_m, rest_s, done_at_ms, plan_set, set_type
         FROM workout_sets WHERE workout_exercise_id = ?1 ORDER BY position",
    )?;
    let found = statement.query_map([row_id], |r| {
        let set = SetRow {
            id: r.get(0)?,
            set_type: SetType::Normal,
            values: Values {
                weight_grams: r.get(1)?,
                reps: r.get(2)?,
                duration_s: r.get(3)?,
                distance_m: r.get(4)?,
            },
            rest_s: r.get(5)?,
            done_at_ms: r.get(6)?,
            plan_set: r.get::<_, Option<i64>>(7)?.map(|i| i as usize),
        };
        Ok((set, r.get::<_, String>(8)?))
    })?;
    found
        .map(|item| {
            let (set, set_type) = item?;
            Ok(SetRow {
                set_type: from_json(&set_type)?,
                ..set
            })
        })
        .collect()
}
