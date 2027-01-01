//! Finishing a workout, and everything about finished ones.
use std::collections::HashSet;

use anyhow::{ensure, Context};
use rusqlite::{params, Connection};

use crate::db::from_json;
use crate::offer::{self, LastTime};
use crate::settings;
use crate::state::{ExerciseRow, SetRow, State};
use crate::weeks::TRAINED;
use crate::{
    catalog, routines, workout, ExerciseSession, FinishCheck, PlannedSet, Result, Routine,
    RoutineExercise, Section, Store, Values, Workout, WorkoutPerson, WorkoutSummary,
};

/// Finished workouts containing an exercise, newest first, each with its done sets in order.
/// Only those before `before` in the order of `(started_ms, id)`. With `work`, only what was done
/// as the workout part, or only what was done around it.
pub(crate) fn sessions(
    db: &Connection,
    exercise_id: &str,
    before: (i64, i64),
    limit: i64,
    work: Option<bool>,
) -> Result<Vec<ExerciseSession>> {
    let mut workouts = db.prepare_cached(
        // Walks back from the newest and stops at the limit, so years of history cost nothing.
        "SELECT w.id, w.started_ms FROM workouts w
         WHERE w.ended_ms IS NOT NULL AND (w.started_ms, w.id) < (?3, ?4) AND EXISTS (
             SELECT 1 FROM workout_exercises e JOIN workout_sets s ON s.workout_exercise_id = e.id
             WHERE e.exercise_id = ?1 AND e.workout_id = w.id AND s.done_at_ms IS NOT NULL
                 AND (?5 IS NULL OR (e.section = '\"Workout\"') = ?5))
         ORDER BY w.started_ms DESC, w.id DESC LIMIT ?2",
    )?;
    let mut sets = db.prepare_cached(
        "SELECT s.weight_grams, s.reps, s.duration_s, s.distance_m, s.set_type FROM workout_exercises e
         JOIN workout_sets s ON s.workout_exercise_id = e.id
         WHERE e.workout_id = ?1 AND e.exercise_id = ?2 AND s.done_at_ms IS NOT NULL
             AND (?3 IS NULL OR (e.section = '\"Workout\"') = ?3)
         ORDER BY e.position, s.position",
    )?;
    let found = workouts.query_map(
        params![exercise_id, limit.max(0), before.0, before.1, work],
        |r| Ok((r.get::<_, i64>(0)?, r.get(1)?)),
    )?;
    found
        .map(|item| {
            let (workout_id, started_ms) = item?;
            let found = sets.query_map(params![workout_id, exercise_id, work], |r| {
                let values = Values {
                    weight_grams: r.get(0)?,
                    reps: r.get(1)?,
                    duration_s: r.get(2)?,
                    distance_m: r.get(3)?,
                };
                Ok((values, r.get::<_, String>(4)?))
            })?;
            let mut session = ExerciseSession {
                workout_id,
                started_ms,
                sets: Vec::new(),
                set_types: Vec::new(),
            };
            for set in found {
                let (values, set_type) = set?;
                session.sets.push(values);
                session.set_types.push(from_json(&set_type)?);
            }
            Ok(session)
        })
        .collect()
}

/// The done sets from the latest finished workout with this exercise on the same side of the
/// line: working sets are not filled from a warm-up, nor the other way round.
pub(crate) fn last_time(db: &Connection, exercise_id: &str, part: Section) -> Result<LastTime> {
    let work = Some(part == Section::Workout);
    let latest = sessions(db, exercise_id, (i64::MAX, i64::MAX), 1, work)?.pop();
    let Some(session) = latest else {
        return Ok(LastTime::default());
    };
    let plan: Option<String> = db.query_row(
        "SELECT plan FROM workouts WHERE id = ?1",
        [session.workout_id],
        |r| r.get(0),
    )?;
    let plan: Option<Routine> = plan.map(|p| from_json(&p)).transpose()?;
    let planned = plan
        .iter()
        .flat_map(|p| &p.exercises)
        .filter(|e| e.exercise_id == exercise_id && e.section == Section::Workout)
        .flat_map(|e| &e.sets)
        .filter(|s| offer::is_working(s.set_type))
        .count();
    Ok(LastTime {
        sets: session.set_types.into_iter().zip(session.sets).collect(),
        planned,
    })
}

/// What the person wrote on this exercise the latest time they wrote anything, unless they cleared
/// it since. A note that was only the one of that workout's plan is not theirs.
pub(crate) fn last_note(db: &Connection, exercise_id: &str) -> Result<Option<String>> {
    let since = settings::notes_cleared(db)?.get(exercise_id).copied();
    let mut query = db.prepare_cached(
        "SELECT e.notes, w.id FROM workout_exercises e JOIN workouts w ON w.id = e.workout_id
         WHERE e.exercise_id = ?1 AND e.notes <> '' AND w.ended_ms IS NOT NULL AND w.started_ms >= ?2
         ORDER BY w.started_ms DESC, w.id DESC, e.position",
    )?;
    let mut plan_of = db.prepare_cached("SELECT plan FROM workouts WHERE id = ?1")?;
    let mut found = query.query(params![exercise_id, since.unwrap_or(i64::MIN)])?;
    // A plan's note comes with every workout of it. Each text is looked up in one plan only, or
    // years of them would be read before a workout could start.
    let mut coached = HashSet::new();
    while let Some(row) = found.next()? {
        let note: String = row.get(0)?;
        if coached.contains(&note) {
            continue;
        }
        let plan: Option<String> = plan_of.query_row([row.get::<_, i64>(1)?], |r| r.get(0))?;
        let plan: Option<Routine> = plan.map(|p| from_json(&p)).transpose()?;
        let mut planned = plan.iter().flat_map(|p| &p.exercises);
        if !planned.any(|e| e.exercise_id == exercise_id && e.notes == note) {
            return Ok(Some(note));
        }
        coached.insert(note);
    }
    Ok(None)
}

/// The routine a workout came from, if it is still exactly as it was at the start.
fn untouched_routine(db: &Connection, state: &State) -> Result<Option<Routine>> {
    // A lighter day is for that day only: nothing of it is offered to the routine.
    let (Some(id), Some(plan), false) = (state.routine_id, &state.plan, state.lighter) else {
        return Ok(None);
    };
    Ok(routines::find(db, id)?.filter(|stored| stored == plan))
}

/// Whether exercises or sets were added, removed, replaced or reordered. Values do not count.
fn differs_from_plan(state: &State, plan: &Routine) -> bool {
    let actual: Vec<(Option<usize>, Vec<Option<usize>>)> = state
        .rows
        .chunk_by(|a, b| a.slot == b.slot)
        .map(|rows| {
            let sets = rows.iter().flat_map(|r| &r.sets);
            (rows[0].plan_index, sets.map(|s| s.plan_set).collect())
        })
        .collect();
    let planned: Vec<(Option<usize>, Vec<Option<usize>>)> = plan
        .exercises
        .iter()
        .enumerate()
        .map(|(i, e)| (Some(i), (0..e.sets.len()).map(Some).collect()))
        .collect();
    actual != planned
}

/// The plan with today's structure. What was already planned keeps its targets and notes.
fn updated_routine(state: &State, plan: &Routine) -> Routine {
    let mut slots: Vec<Vec<&ExerciseRow>> = Vec::new();
    for row in &state.rows {
        match slots.iter_mut().find(|s| s[0].slot == row.slot) {
            Some(slot) => slot.push(row),
            None => slots.push(vec![row]),
        }
    }
    let exercises = slots
        .iter()
        .filter_map(|rows| {
            let first = rows[0];
            let planned = first.plan_index.and_then(|i| plan.exercises.get(i));
            let sets: Vec<PlannedSet> = rows
                .iter()
                .flat_map(|r| r.sets.iter().map(move |set| (r, set)))
                .map(|(row, set)| {
                    let stood_in = row.exercise_id != row.planned_exercise_id;
                    let old = set.plan_set.and_then(|i| planned?.sets.get(i));
                    // A set added to a stand-in says nothing of what was planned: its numbers are
                    // for another exercise. It asks what the last planned set does.
                    let old = old.or_else(|| planned?.sets.last().filter(|_| stood_in));
                    old.cloned().unwrap_or_else(|| PlannedSet {
                        set_type: set.set_type,
                        target: if stood_in {
                            Values::default()
                        } else {
                            set.values.clone()
                        },
                        reps_max: None,
                        rest_s: set.rest_s,
                    })
                })
                .collect();
            // All sets taken away means the exercise was dropped.
            if sets.is_empty() && planned.is_none_or(|p| !p.sets.is_empty()) {
                return None;
            }
            Some(RoutineExercise {
                exercise_id: first.planned_exercise_id.clone(),
                section: first.section,
                notes: planned.map_or(&first.notes, |p| &p.notes).clone(),
                alternatives: planned
                    .map_or(&first.alternatives, |p| &p.alternatives)
                    .clone(),
                sets,
            })
        })
        .collect();
    Routine {
        id: plan.id,
        name: plan.name.clone(),
        exercises,
    }
}

fn tidy_name(name: String) -> String {
    match name.trim() {
        "" => "Workout".into(),
        trimmed => trimmed.into(),
    }
}

/// Those started at or after `from`, and before `to` in the order of `(started_ms, id)`.
fn summaries(
    db: &Connection,
    from: i64,
    to: (i64, i64),
    limit: i64,
) -> Result<Vec<WorkoutSummary>> {
    let mut statement = db.prepare(&format!(
        "SELECT id, name, started_ms, ended_ms, {TRAINED} FROM workouts
         WHERE ended_ms IS NOT NULL AND started_ms >= ?1 AND (started_ms, id) < (?2, ?3)
         ORDER BY started_ms DESC, id DESC LIMIT ?4",
    ))?;
    let found = statement.query_map(params![from, to.0, to.1, limit], |r| {
        Ok(WorkoutSummary {
            id: r.get(0)?,
            name: r.get(1)?,
            started_ms: r.get(2)?,
            ended_ms: r.get(3)?,
            sets: 0,
            exercise_ids: Vec::new(),
            counts: r.get(4)?,
        })
    })?;
    let mut list = found.collect::<rusqlite::Result<Vec<_>>>()?;
    let mut rows = db.prepare(
        // Sets of the workout part, and its exercises first: they stand for the workout.
        "SELECT e.exercise_id, iif(e.section = '\"Workout\"', count(s.done_at_ms), 0)
         FROM workout_exercises e JOIN workout_sets s ON s.workout_exercise_id = e.id
         WHERE e.workout_id = ?1 GROUP BY e.id ORDER BY e.section <> '\"Workout\"', e.position",
    )?;
    for summary in &mut list {
        let found = rows.query_map([summary.id], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?))
        })?;
        for row in found {
            let (exercise_id, sets) = row?;
            summary.sets += sets;
            if !summary.exercise_ids.contains(&exercise_id) {
                summary.exercise_ids.push(exercise_id);
            }
        }
    }
    Ok(list)
}

/// The first row of the workout part, to tell later that there was one.
fn workout_row(rows: &[ExerciseRow]) -> Option<ExerciseRow> {
    rows.iter().find(|r| r.section == Section::Workout).cloned()
}

/// A row for the workout part of the routine this workout came from, when every exercise of it
/// was taken out: the workout had such a part all the same.
fn taken_out(db: &Connection, state: &mut State) -> Result<Option<ExerciseRow>> {
    let stored = match (&state.plan, state.routine_id) {
        (Some(plan), _) => Some(plan.clone()),
        (None, Some(id)) => routines::find(db, id)?,
        (None, None) => None,
    };
    let planned = stored.into_iter().flat_map(|r| r.exercises);
    let Some(first) = planned.into_iter().find(|e| e.section == Section::Workout) else {
        return Ok(None);
    };
    Ok(Some(ExerciseRow {
        id: state.new_id(),
        slot: state.rows.iter().map(|r| r.slot + 1).max().unwrap_or(0),
        planned_exercise_id: first.exercise_id.clone(),
        exercise_id: first.exercise_id,
        plan_index: None,
        notes: String::new(),
        alternatives: Vec::new(),
        section: Section::Workout,
        skipped: false,
        sets: Vec::new(),
    }))
}

/// A finished workout keeps no exercise without sets, so one that trained nothing of its workout
/// part would look like one that never had one, such as stretches alone. It keeps one empty, skipped
/// row of that part to say so. Nothing shows it.
fn keep_mark(rows: &mut Vec<ExerciseRow>, was: Option<ExerciseRow>) {
    if let Some(mut mark) = was.filter(|_| workout_row(rows).is_none()) {
        mark.sets.clear();
        mark.skipped = true;
        rows.push(mark);
    }
}

/// Rows as edited by the user. Ids are kept only if they already belong to this workout.
fn edited_rows(
    db: &Connection,
    state: &mut State,
    edited: Workout,
    ended_ms: i64,
) -> Result<Vec<ExerciseRow>> {
    let mut row_ids: Vec<i64> = state.rows.iter().map(|r| r.id).collect();
    let mut set_ids: Vec<i64> = state.sets().map(|s| s.id).collect();
    let claim =
        |ids: &mut Vec<i64>, id: i64, state: &mut State| match ids.iter().position(|&x| x == id) {
            Some(i) => ids.swap_remove(i),
            None => state.new_id(),
        };
    let mut rows = Vec::new();
    for (slot, exercise) in edited.exercises.into_iter().enumerate() {
        if exercise.sets.is_empty() {
            continue;
        }
        let kind = catalog::get(db, &exercise.exercise.id)?.kind;
        let mut sets = Vec::new();
        for set in exercise.sets {
            workout::check_complete(kind, &set.values)?;
            ensure!(set.rest_s >= 0, "Rest cannot be negative");
            sets.push(SetRow {
                id: claim(&mut set_ids, set.id, state),
                set_type: set.set_type,
                values: set.values.clone(),
                rest_s: set.rest_s,
                done_at_ms: set.done_at_ms.or(Some(ended_ms)),
                plan_set: None,
            });
        }
        rows.push(ExerciseRow {
            id: claim(&mut row_ids, exercise.id, state),
            slot: slot as i64,
            planned_exercise_id: exercise.exercise.id.clone(),
            exercise_id: exercise.exercise.id,
            plan_index: None,
            notes: exercise.notes,
            alternatives: exercise.alternatives,
            section: exercise.section,
            skipped: false,
            sets,
        });
    }
    ensure!(!rows.is_empty(), "A workout needs at least one set");
    Ok(rows)
}

impl Store {
    pub fn finish_check(&self) -> Result<FinishCheck> {
        let state = State::active(&self.db)?;
        let done = state.sets().filter(|s| s.done_at_ms.is_some()).count() as i64;
        // A warm-up or stretch not done is nothing missed.
        let undone = state
            .rows
            .iter()
            .filter(|r| r.section == Section::Workout)
            .flat_map(|r| &r.sets)
            .filter(|s| s.done_at_ms.is_none())
            .count() as i64;
        let plan = untouched_routine(&self.db, &state)?;
        Ok(FinishCheck {
            done,
            undone,
            routine_changed: plan.is_some_and(|p| differs_from_plan(&state, &p)),
        })
    }

    /// Drops what was not done. The routine is rewritten only on request and only if its shape changed.
    pub fn finish_workout(
        &mut self,
        name: String,
        notes: String,
        ended_ms: i64,
        update_routine: bool,
    ) -> Result<i64> {
        let tx = self.db.transaction()?;
        let mut state = State::active(&tx)?;
        ensure!(
            state.sets().any(|s| s.done_at_ms.is_some()),
            "No sets are done yet. Discard the workout instead"
        );
        if update_routine {
            // Before the undone sets go, so they stay part of the plan.
            if let Some(plan) = untouched_routine(&tx, &state)? {
                if differs_from_plan(&state, &plan) {
                    routines::write(&tx, updated_routine(&state, &plan))?;
                }
            }
        }
        let was = match workout_row(&state.rows) {
            Some(row) => Some(row),
            None => taken_out(&tx, &mut state)?,
        };
        for row in &mut state.rows {
            row.sets.retain(|s| s.done_at_ms.is_some());
        }
        state.rows.retain(|r| !r.sets.is_empty());
        keep_mark(&mut state.rows, was);
        state.rest = None;
        state.hold = None;
        state.current_set = None;
        state.ended_ms = Some(ended_ms.max(state.started_ms));
        state.name = tidy_name(name);
        state.notes = notes;
        state.save(&tx)?;
        tx.commit()?;
        Ok(state.id)
    }

    pub fn discard_workout(&mut self) -> Result<()> {
        let changed = self
            .db
            .execute("DELETE FROM workouts WHERE ended_ms IS NULL", [])?;
        ensure!(changed == 1, "No workout is running");
        Ok(())
    }

    /// Finished workouts, newest first; pass the last one's `(started_ms, id)` to get the next page.
    pub fn workouts(&self, after: Option<(i64, i64)>, limit: i64) -> Result<Vec<WorkoutSummary>> {
        let before = after.unwrap_or((i64::MAX, i64::MAX));
        summaries(&self.db, i64::MIN, before, limit.max(0))
    }

    /// Those started from `from_ms` up to, not including, `to_ms`.
    pub fn workouts_between(&self, from_ms: i64, to_ms: i64) -> Result<Vec<WorkoutSummary>> {
        summaries(&self.db, from_ms, (to_ms, i64::MIN), -1)
    }

    pub fn workout(&self, id: i64) -> Result<Workout> {
        State::load(&self.db, id)?.view(&self.db)
    }

    /// Replaces a finished workout with the edited one, or changes nothing.
    pub fn edit_workout(&mut self, edited: Workout) -> Result<()> {
        let tx = self.db.transaction()?;
        let mut state = State::load(&tx, edited.id)?;
        let stored_end = state
            .ended_ms
            .context("Finish the workout before editing it")?;
        state.started_ms = edited.started_ms;
        let ended_ms = edited.ended_ms.unwrap_or(stored_end).max(edited.started_ms);
        state.ended_ms = Some(ended_ms);
        state.name = tidy_name(edited.name.clone());
        state.notes = edited.notes.clone();
        let was = workout_row(&state.rows);
        state.rows = edited_rows(&tx, &mut state, edited, ended_ms)?;
        keep_mark(&mut state.rows, was);
        state.save(&tx)?;
        tx.commit()?;
        Ok(())
    }

    pub fn delete_workout(&mut self, id: i64) -> Result<()> {
        let changed = self.db.execute(
            "DELETE FROM workouts WHERE id = ?1 AND ended_ms IS NOT NULL",
            [id],
        )?;
        ensure!(changed == 1, "That finished workout does not exist");
        Ok(())
    }

    /// Who the workout was trained with, in place of whoever was noted before.
    pub fn set_workout_people(&mut self, id: i64, people: &[WorkoutPerson]) -> Result<()> {
        let tx = self.db.transaction()?;
        tx.execute("DELETE FROM workout_people WHERE workout_id = ?1", [id])?;
        for one in people {
            tx.prepare_cached(
                "INSERT INTO workout_people (workout_id, account_id, name) VALUES (?1, ?2, ?3)",
            )?
            .execute(params![id, one.account, one.name])?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn workout_people(&self, id: i64) -> Result<Vec<WorkoutPerson>> {
        people_of(&self.db, id)
    }

    /// Who was trained with in the finished workouts that began from `from_ms` up to `to_ms`, whoever
    /// was there most often first, each under the latest name.
    pub fn people_between(&self, from_ms: i64, to_ms: i64) -> Result<Vec<WorkoutPerson>> {
        let mut statement = self.db.prepare(
            // With max(), the other columns are of its row.
            "SELECT p.account_id, p.name, max(w.started_ms) AS last
             FROM workout_people p JOIN workouts w ON w.id = p.workout_id
             WHERE w.ended_ms IS NOT NULL AND w.started_ms >= ?1 AND w.started_ms < ?2
             GROUP BY p.account_id ORDER BY count(*) DESC, last DESC, p.account_id",
        )?;
        let found = statement.query_map([from_ms, to_ms], |r| {
            Ok(WorkoutPerson {
                account: r.get(0)?,
                name: r.get(1)?,
            })
        })?;
        Ok(found.collect::<rusqlite::Result<_>>()?)
    }

    /// Newest first; pass the last one's `(started_ms, workout_id)` to get the next page.
    pub fn exercise_history(
        &self,
        exercise_id: &str,
        after: Option<(i64, i64)>,
        limit: i64,
    ) -> Result<Vec<ExerciseSession>> {
        let before = after.unwrap_or((i64::MAX, i64::MAX));
        sessions(&self.db, exercise_id, before, limit, None)
    }

    /// The same, of the workout part alone: nothing that was done to warm up or to stretch.
    pub fn work_history(
        &self,
        exercise_id: &str,
        after: Option<(i64, i64)>,
        limit: i64,
    ) -> Result<Vec<ExerciseSession>> {
        let before = after.unwrap_or((i64::MAX, i64::MAX));
        sessions(&self.db, exercise_id, before, limit, Some(true))
    }

    /// The first working set of the latest workout that had one: what "last time" means where
    /// there is room for one set only. Warm-up and drop sets, and the warm-up and stretch parts,
    /// do not count.
    pub fn last_working_set(&self, exercise_id: &str) -> Result<Option<Values>> {
        let mut before = (i64::MAX, i64::MAX);
        while let Some(session) = sessions(&self.db, exercise_id, before, 1, Some(true))?.pop() {
            if let Some(i) = session.set_types.iter().position(|&t| offer::is_working(t)) {
                return Ok(session.sets.into_iter().nth(i));
            }
            before = (session.started_ms, session.workout_id);
        }
        Ok(None)
    }
}

pub(crate) fn people_of(db: &Connection, workout: i64) -> Result<Vec<WorkoutPerson>> {
    let mut statement = db.prepare_cached(
        "SELECT account_id, name FROM workout_people WHERE workout_id = ?1 ORDER BY rowid",
    )?;
    let found = statement.query_map([workout], |r| {
        Ok(WorkoutPerson {
            account: r.get(0)?,
            name: r.get(1)?,
        })
    })?;
    Ok(found.collect::<rusqlite::Result<_>>()?)
}
