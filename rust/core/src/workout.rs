//! The running workout. Every call here is one transaction and returns the new state.
use anyhow::{bail, ensure, Context};
use rusqlite::Connection;

use crate::offer::{self, LastTime};
use crate::state::{ExerciseRow, SetRow, State};
use crate::{
    catalog, history, routines, settings, Feel, Hold, Kind, PlannedSet, Rest, Result, Routine,
    RunningRow, Section, SetType, StepUp, Store, Values, Workout,
};

/// How a workout is begun. `Look` only asks what would be offered.
#[derive(Clone, Copy)]
enum Start {
    Usual,
    Lighter,
    /// For less time: the first [`SHORT`] exercises, lighter too where the day is.
    Shorter(bool),
    Look(bool),
}

/// How many exercises of the workout part a shorter day keeps.
const SHORT: usize = 4;

pub(crate) fn refuse_negative(v: &Values) -> Result<()> {
    let all = [v.weight_grams, v.reps, v.duration_s, v.distance_m];
    ensure!(
        all.iter().flatten().all(|&n| n >= 0),
        "Numbers cannot be negative"
    );
    Ok(())
}

/// What a set needs before it counts. A missing weight is allowed.
pub(crate) fn check_complete(kind: Kind, v: &Values) -> Result<()> {
    refuse_negative(v)?;
    if kind.is_timed() {
        ensure!(v.duration_s >= Some(1), "Enter a time first");
    } else {
        ensure!(v.reps >= Some(1), "Enter the reps first");
    }
    Ok(())
}

/// Where a set is, as (row, set) indexes.
fn find_set(state: &State, set_id: i64) -> Result<(usize, usize)> {
    state
        .rows
        .iter()
        .enumerate()
        .find_map(|(r, row)| Some((r, row.sets.iter().position(|s| s.id == set_id)?)))
        .context("That set is not in the running workout")
}

fn find_row(state: &State, row_id: i64) -> Result<usize> {
    state
        .rows
        .iter()
        .position(|r| r.id == row_id)
        .context("That exercise is not in the running workout")
}

/// The first set still to do, from a place in the whole workout onwards, then from the start.
fn next_undone(state: &State, from: usize) -> Option<i64> {
    todo(state)
        .skip(from)
        .find(|&(_, todo, _)| todo)
        .map(|(_, _, id)| id)
        .or_else(|| first_undone(state))
}

/// Each set of the workout with its row, and whether it is still to do. Nothing of a skipped
/// exercise is.
fn todo(state: &State) -> impl Iterator<Item = (&ExerciseRow, bool, i64)> {
    state.rows.iter().flat_map(|r| {
        r.sets
            .iter()
            .map(move |s| (r, s.done_at_ms.is_none() && !r.skipped, s.id))
    })
}

/// The set to go back to: the first one still to do, passing over a warm-up once something after
/// it is done, for its time is over.
fn first_undone(state: &State) -> Option<i64> {
    let trained = state
        .rows
        .iter()
        .filter(|r| r.section != Section::WarmUp)
        .flat_map(|r| &r.sets)
        .any(|s| s.done_at_ms.is_some());
    todo(state)
        .find(|&(r, todo, _)| todo && !(trained && r.section == Section::WarmUp))
        .map(|(_, _, id)| id)
}

/// Two exercises in turn: when the set done before this one, on the row at `done`, was of another
/// exercise of the workout part with sets left, that one is next. It follows from the times of the
/// sets, so nothing is stored. A drop set follows its set at once, and the two count as one.
fn turn(state: &State, done: usize, set_id: i64) -> Option<i64> {
    if state.rows[done].section != Section::Workout {
        return None;
    }
    let sets = &state.rows[done].sets;
    let at = sets.iter().position(|s| s.id == set_id)?;
    let next = sets[at + 1..].iter().find(|s| s.done_at_ms.is_none());
    if next.is_some_and(|s| s.set_type == SetType::Drop) {
        return None;
    }
    let mut from = at;
    while from > 0 && sets[from].set_type == SetType::Drop {
        from -= 1;
    }
    let this = &sets[from..=at];
    let (other, _) = state
        .rows
        .iter()
        .enumerate()
        .flat_map(|(r, row)| row.sets.iter().map(move |s| (r, s)))
        .filter(|(_, s)| this.iter().all(|mine| mine.id != s.id))
        .filter_map(|(r, s)| Some((r, s.done_at_ms?)))
        .max_by_key(|&(_, at)| at)?;
    let row = &state.rows[other];
    if other == done || row.section != Section::Workout || row.skipped {
        return None;
    }
    row.sets
        .iter()
        .find(|s| s.done_at_ms.is_none())
        .map(|s| s.id)
}

/// Sets and rows that were just skipped take the rest and the selection with them; brought back,
/// the first of them to do is selected.
fn after_skipping(state: &mut State, from: usize, skipped: bool) {
    let skipped_ids: Vec<i64> = state
        .rows
        .iter()
        .filter(|r| r.skipped)
        .flat_map(|r| r.sets.iter().map(|s| s.id))
        .collect();
    if state
        .rest
        .is_some_and(|r| skipped_ids.contains(&r.after_set))
    {
        state.rest = None;
    }
    let on_it = state
        .current_set
        .is_some_and(|id| skipped_ids.contains(&id));
    // The set in hand stays there when what is brought back comes after it anyway.
    let in_hand = state
        .sets()
        .position(|s| Some(s.id) == state.current_set && s.done_at_ms.is_none());
    if !skipped {
        if in_hand.is_none_or(|at| at >= from) {
            state.current_set = next_undone(state, from).or(state.current_set);
        }
    } else if on_it {
        state.rest = None;
        state.current_set = next_undone(state, from);
    }
}

/// Down in steps until a tenth is off, but never below one step, nor under 2 kg from as much.
fn lighter(grams: i64, pounds: bool, chosen: Option<i64>) -> i64 {
    // A gram of slack undoes the rounding to grams.
    let aim = (grams.saturating_mul(9) + 10) / 10;
    let one = offer::stepped_weight(0, pounds, chosen, true);
    let mut weight = grams;
    while weight > aim {
        let next = offer::stepped_weight(weight, pounds, chosen, false);
        if next >= weight || next < one || (grams >= 2000 && next < 2000) {
            break;
        }
        weight = next;
    }
    weight
}

/// Takes the last of three or more working sets of each exercise of the workout part, for a
/// lighter day. It goes from the workout's copy of the plan as well, so that next time does not
/// count it as planned and missed. [`refill`] takes the weight off.
fn drop_a_set(state: &mut State) {
    for row in &mut state.rows {
        let working = |s: &SetRow| s.set_type != SetType::WarmUp;
        if row.section != Section::Workout || row.sets.iter().filter(|s| working(s)).count() < 3 {
            continue;
        }
        let Some(last) = row.sets.iter().rposition(working) else {
            continue;
        };
        row.sets.remove(last);
        let planned = row
            .plan_index
            .and_then(|i| state.plan.as_mut()?.exercises.get_mut(i));
        if let Some(planned) = planned {
            planned.sets.remove(last);
        }
        for (i, set) in row.sets.iter_mut().enumerate() {
            set.plan_set = set.plan_set.map(|_| i);
        }
    }
}

/// The place of a row's first set, counted across the whole workout.
fn flat_index(state: &State, row: usize) -> usize {
    state.rows[..row].iter().map(|r| r.sets.len()).sum()
}

/// After adding sets: move to the new one only if there was nothing left to do where we were.
fn select_if_idle(state: &mut State, new_set: Option<i64>) {
    let busy = state
        .sets()
        .any(|s| Some(s.id) == state.current_set && s.done_at_ms.is_none());
    if !busy {
        state.current_set = new_set.or(state.current_set);
    }
}

/// After removing sets: drop a rest that belonged to one and move on from a vanished selection.
fn forget_sets(state: &mut State, removed: &[SetRow], from: usize) {
    let gone = |id: i64| removed.iter().any(|s| s.id == id);
    if state.rest.is_some_and(|r| gone(r.after_set)) {
        state.rest = None;
    }
    if state.current_set.is_some_and(gone) {
        state.current_set = next_undone(state, from);
    }
}

fn new_set(state: &mut State, values: Values, rest_s: i64) -> SetRow {
    SetRow {
        id: state.new_id(),
        set_type: SetType::Normal,
        values,
        rest_s,
        done_at_ms: None,
        plan_set: None,
    }
}

fn next_slot(state: &State) -> i64 {
    state.rows.iter().map(|r| r.slot + 1).max().unwrap_or(0)
}

/// The kinds of the sets of an exercise in the rows before one, on the same side of the line, to
/// line up with last time.
fn sets_before(state: &State, row: usize, exercise_id: &str, part: Section) -> Vec<SetType> {
    state.rows[..row]
        .iter()
        .filter(|r| r.exercise_id == exercise_id)
        .filter(|r| (r.section == Section::Workout) == (part == Section::Workout))
        .flat_map(|r| r.sets.iter().map(|s| s.set_type))
        .collect()
}

/// What the plan asked for in this row's place.
fn planned_sets<'a>(state: &'a State, row: &ExerciseRow) -> &'a [PlannedSet] {
    row.plan_index
        .and_then(|i| state.plan.as_ref()?.exercises.get(i))
        .map_or(&[], |e| &e.sets)
}

/// The weight of the one working set done of an exercise never done before, while another waits.
/// Until the second is done the person may say how the first felt.
pub(crate) fn first_weight(row: &ExerciseRow, kind: Kind, last: &LastTime) -> Option<i64> {
    let weighed = matches!(
        kind,
        Kind::WeightReps | Kind::BodyweightAdded | Kind::BodyweightAssisted
    );
    if !weighed || row.section != Section::Workout || row.skipped || !last.sets.is_empty() {
        return None;
    }
    let working = || row.sets.iter().filter(|s| offer::is_working(s.set_type));
    let mut done = working().filter(|s| s.done_at_ms.is_some());
    let first = done.next()?.values.weight_grams.filter(|&w| w > 0)?;
    let waits = working().any(|s| s.done_at_ms.is_none());
    (done.next().is_none() && waits).then_some(first)
}

/// Whether this row's exercise is due for more weight, or less help.
pub(crate) fn step_up(
    db: &Connection,
    state: &State,
    row: &ExerciseRow,
    kind: Kind,
    last: &LastTime,
) -> Result<Option<StepUp>> {
    // A lighter day asks for less, never for more.
    if row.section != Section::Workout || state.lighter {
        return Ok(None);
    }
    let planned: Vec<&PlannedSet> = planned_sets(state, row)
        .iter()
        .filter(|s| offer::is_working(s.set_type))
        .collect();
    let as_planned = row.planned_exercise_id == row.exercise_id;
    let settings = settings::get(db)?;
    let chosen = settings.weight_steps.get(&row.exercise_id).copied();
    Ok(offer::step_up(
        kind,
        &planned,
        as_planned,
        last,
        settings.pounds,
        chosen,
    ))
}

/// The numbers for each set of the row at `at`, from its plan and last time. For a stand-in, the
/// planned weight never carries over, because it says nothing about that exercise; planned reps,
/// time and distance do where it has none of its own. Back on the planned exercise, its targets
/// apply again.
fn offered(db: &Connection, state: &State, at: usize) -> Result<Vec<Values>> {
    let row = &state.rows[at];
    let id = &row.exercise_id;
    let last = history::last_time(db, id, row.section)?;
    let step = step_up(db, state, row, catalog::get(db, id)?.kind, &last)?;
    let as_planned = row.planned_exercise_id == *id;
    let planned = planned_sets(state, row);
    let mut before = sets_before(state, at, id, row.section);
    let values = row.sets.iter().map(|set| {
        let place = offer::place(&before, set.set_type);
        let mine = last.for_set(set.set_type, place);
        before.push(set.set_type);
        let plan = set.plan_set.and_then(|i| planned.get(i));
        // An added set has no place in the plan: it asks for the reps of the last planned one.
        let asked = plan.or_else(|| planned.last());
        let reps_max = asked.and_then(|p| p.reps_max);
        let mut target = asked.map(|p| p.target.clone()).unwrap_or_default();
        if plan.is_none() {
            target.weight_grams = None;
        }
        if !as_planned {
            // What this very set did last time wins over the plan, which wins over another set's.
            let own = last.same(set.set_type, place).cloned().unwrap_or_default();
            target.weight_grams = None;
            if offer::range(&target, reps_max).is_none() {
                target.reps = own.reps.or(target.reps);
            }
            target.duration_s = own.duration_s.or(target.duration_s);
            target.distance_m = own.distance_m.or(target.distance_m);
        }
        match &step {
            Some(step) if plan.is_some() && offer::is_working(set.set_type) => {
                offer::stepped(target, step)
            }
            _ => offer::offer(target, reps_max, mine),
        }
    });
    let pounds = settings::get(db)?.pounds;
    Ok(values.map(|v| in_unit(v, pounds)).collect())
}

/// The offered numbers with a weight that can be loaded in the person's unit.
fn in_unit(values: Values, pounds: bool) -> Values {
    Values {
        weight_grams: values.weight_grams.map(|g| offer::loadable(g, pounds)),
        ..values
    }
}

/// Fills the undone sets of the row at `at` for the exercise it now has.
fn refill(db: &Connection, state: &mut State, at: usize) -> Result<()> {
    let values = offered(db, state, at)?;
    let row = &mut state.rows[at];
    // Help is left as it is: less of it would be harder.
    let less = state.lighter
        && row.section == Section::Workout
        && catalog::get(db, &row.exercise_id)?.kind != Kind::BodyweightAssisted;
    let settings = settings::get(db)?;
    let chosen = settings.weight_steps.get(&row.exercise_id).copied();
    for (set, mut values) in row.sets.iter_mut().zip(values) {
        if set.done_at_ms.is_none() {
            if less && set.set_type != SetType::WarmUp {
                values.weight_grams = values
                    .weight_grams
                    .map(|g| lighter(g, settings.pounds, chosen));
            }
            set.values = values;
        }
    }
    Ok(())
}

impl Store {
    /// Runs one change to the running workout and saves it, or nothing at all.
    fn change(
        &mut self,
        edit: impl FnOnce(&Connection, &mut State) -> Result<()>,
    ) -> Result<Workout> {
        let tx = self.db.transaction()?;
        let mut state = State::active(&tx)?;
        edit(&tx, &mut state)?;
        // A time is held for the set in hand only, and only until that is done.
        let holds = |id| {
            state.rows.iter().filter(|r| !r.skipped).any(|r| {
                let mut sets = r.sets.iter();
                sets.any(|s| s.id == id && s.done_at_ms.is_none())
            })
        };
        state.hold = state
            .hold
            .filter(|h| state.current_set == Some(h.set_id) && holds(h.set_id));
        state.save(&tx)?;
        let workout = state.view(&tx)?;
        tx.commit()?;
        Ok(workout)
    }

    /// Copies what it needs from the routine, so later edits to the routine leave it alone.
    pub fn start_workout(&mut self, routine_id: Option<i64>, now_ms: i64) -> Result<Workout> {
        let routine = match routine_id {
            Some(id) => Some(routines::find(&self.db, id)?.context("That workout does not exist")?),
            None => None,
        };
        self.begin(routine_id, routine, now_ms, Start::Usual)
    }

    /// The same with less to lift, for a day after a break.
    pub fn start_lighter(&mut self, routine_id: i64, now_ms: i64) -> Result<Workout> {
        let routine = routines::find(&self.db, routine_id)?;
        let routine = routine.context("That workout does not exist")?;
        self.begin(Some(routine_id), Some(routine), now_ms, Start::Lighter)
    }

    /// Only the first exercises of the routine, for today: the warm-up and the stretch stay. What
    /// is left out is not in the workout's copy of the plan, so it is not missed, and the routine is
    /// not offered a change.
    pub fn start_shorter(
        &mut self,
        routine_id: i64,
        lighter: bool,
        now_ms: i64,
    ) -> Result<Workout> {
        let routine = routines::find(&self.db, routine_id)?;
        let routine = routine.context("That workout does not exist")?;
        self.begin(
            Some(routine_id),
            Some(routine),
            now_ms,
            Start::Shorter(lighter),
        )
    }

    /// The weight a workout of this routine would offer for each exercise of the workout part, or
    /// none for body weight and a first time. Nothing is started.
    pub fn offered_weights(&mut self, routine_id: i64, lighter: bool) -> Result<Vec<Option<i64>>> {
        let routine = routines::find(&self.db, routine_id)?;
        let routine = routine.context("That workout does not exist")?;
        let workout = self.begin(Some(routine_id), Some(routine), 0, Start::Look(lighter))?;
        Ok(workout
            .exercises
            .iter()
            .filter(|e| e.section == Section::Workout)
            .map(|e| {
                let working = e.sets.iter().find(|s| s.set_type != SetType::WarmUp);
                working.and_then(|s| s.values.weight_grams)
            })
            .collect())
    }

    /// A workout of a routine that is not among the saved ones, such as someone else's.
    pub fn start_unsaved(&mut self, routine: Routine, now_ms: i64) -> Result<Workout> {
        self.begin(None, Some(routine), now_ms, Start::Usual)
    }

    fn begin(
        &mut self,
        routine_id: Option<i64>,
        routine: Option<Routine>,
        now_ms: i64,
        how: Start,
    ) -> Result<Workout> {
        let tx = self.db.transaction()?;
        ensure!(
            matches!(how, Start::Look(_)) || State::active_id(&tx)?.is_none(),
            "A workout is already running"
        );
        let mut state = State::new("Workout".into(), now_ms);
        if let Some(mut routine) = routine {
            // One that is not saved has not been sorted yet.
            routines::in_parts(&mut routine);
            if matches!(how, Start::Shorter(_)) {
                let mut kept = 0;
                routine.exercises.retain(|e| {
                    kept += usize::from(e.section == Section::Workout);
                    e.section != Section::Workout || kept <= SHORT
                });
            }
            state.routine_id = routine_id;
            state.name = routine.name.clone();
            state.plan = Some(routine.clone());
            state.lighter = matches!(
                how,
                Start::Lighter | Start::Shorter(true) | Start::Look(true)
            );
            for (index, item) in routine.exercises.into_iter().enumerate() {
                let sets = item
                    .sets
                    .iter()
                    .enumerate()
                    .map(|(i, planned)| SetRow {
                        id: state.new_id(),
                        set_type: planned.set_type,
                        values: Values::default(),
                        rest_s: planned.rest_s,
                        done_at_ms: None,
                        plan_set: Some(i),
                    })
                    .collect();
                let row = ExerciseRow {
                    id: state.new_id(),
                    slot: index as i64,
                    exercise_id: item.exercise_id.clone(),
                    planned_exercise_id: item.exercise_id,
                    plan_index: Some(index),
                    notes: item.notes,
                    alternatives: item.alternatives,
                    section: item.section,
                    skipped: false,
                    sets,
                };
                state.rows.push(row);
                refill(&tx, &mut state, index)?;
            }
        }
        if state.lighter {
            drop_a_set(&mut state);
        }
        // Dropping the transaction undoes all of it.
        if matches!(how, Start::Look(_)) {
            return state.view(&tx);
        }
        state.current_set = next_undone(&state, 0);
        state.save(&tx)?;
        settings::set_welcomed(&tx)?;
        let workout = state.view(&tx)?;
        tx.commit()?;
        Ok(workout)
    }

    /// A new workout with the exercises, sets, set types and rests of a finished one, filled in from
    /// last time. It counts as the same routine, but cannot change it: there is no plan to differ from.
    pub fn repeat_workout(&mut self, workout_id: i64, now_ms: i64) -> Result<Workout> {
        let tx = self.db.transaction()?;
        ensure!(
            State::active_id(&tx)?.is_none(),
            "A workout is already running"
        );
        let old = State::load(&tx, workout_id)?;
        ensure!(old.ended_ms.is_some(), "That workout is not finished");
        let mut state = State::new(old.name, now_ms);
        state.routine_id = old.routine_id;
        let pounds = settings::get(&tx)?.pounds;
        for done in old.rows {
            let mark = done.is_mark();
            let last = history::last_time(&tx, &done.exercise_id, done.section)?;
            let mut before = sets_before(&state, state.rows.len(), &done.exercise_id, done.section);
            let sets = done
                .sets
                .into_iter()
                .map(|set| {
                    let mine = last.same(set.set_type, offer::place(&before, set.set_type));
                    before.push(set.set_type);
                    let mine = mine.cloned().unwrap_or_default();
                    SetRow {
                        id: state.new_id(),
                        set_type: set.set_type,
                        values: in_unit(offer::offer(mine, None, Some(&set.values)), pounds),
                        rest_s: set.rest_s,
                        done_at_ms: None,
                        plan_set: None,
                    }
                })
                .collect();
            let row = ExerciseRow {
                id: state.new_id(),
                slot: state.rows.len() as i64,
                planned_exercise_id: done.exercise_id.clone(),
                exercise_id: done.exercise_id,
                plan_index: None,
                notes: done.notes,
                alternatives: done.alternatives,
                section: done.section,
                skipped: mark,
                sets,
            };
            state.rows.push(row);
        }
        state.current_set = next_undone(&state, 0);
        state.save(&tx)?;
        settings::set_welcomed(&tx)?;
        let workout = state.view(&tx)?;
        tx.commit()?;
        Ok(workout)
    }

    pub fn active_workout(&self) -> Result<Option<Workout>> {
        match State::active_id(&self.db)? {
            Some(id) => Ok(Some(State::load(&self.db, id)?.view(&self.db)?)),
            None => Ok(None),
        }
    }

    /// The rows of the running workout, in order; empty without one.
    pub fn running_rows(&self) -> Result<Vec<RunningRow>> {
        let Some(id) = State::active_id(&self.db)? else {
            return Ok(Vec::new());
        };
        let state = State::load(&self.db, id)?;
        let plan = state.plan.as_ref();
        Ok(state
            .rows
            .into_iter()
            .filter(|r| !r.is_mark())
            .map(|r| {
                let planned = r.plan_index.and_then(|i| plan?.exercises.get(i));
                let set = |s: &SetRow| planned?.sets.get(s.plan_set?).cloned();
                RunningRow {
                    id: r.id,
                    sets: r.sets.iter().map(set).collect(),
                    planned: r.planned_exercise_id,
                    slot: r.slot,
                }
            })
            .collect())
    }

    pub fn set_values(&mut self, set_id: i64, values: Values) -> Result<Workout> {
        self.change(|db, state| {
            let (r, s) = find_set(state, set_id)?;
            refuse_negative(&values)?;
            if state.rows[r].sets[s].done_at_ms.is_some() {
                check_complete(catalog::get(db, &state.rows[r].exercise_id)?.kind, &values)?;
            }
            state.rows[r].sets[s].values = values;
            Ok(())
        })
    }

    /// Completing a done set changes nothing, so a double tap is harmless.
    pub fn complete_set(&mut self, set_id: i64, now_ms: i64) -> Result<Workout> {
        self.change(|db, state| {
            let (r, s) = find_set(state, set_id)?;
            let set = state.rows[r].sets[s].clone();
            if set.done_at_ms.is_some() {
                return Ok(());
            }
            let kind = catalog::get(db, &state.rows[r].exercise_id)?.kind;
            check_complete(kind, &set.values)?;
            // Always after the set before, also with a clock that was put back: turns go by it.
            let last = state.sets().filter_map(|s| s.done_at_ms).max();
            let at = last.map_or(now_ms, |last| now_ms.max(last.saturating_add(1)));
            state.rows[r].sets[s].done_at_ms = Some(at);
            state.rows[r].skipped = false;
            // The first time there is nothing to fill in from, so the weight just used is the guess.
            for later in &mut state.rows[r].sets[s + 1..] {
                if later.done_at_ms.is_none() && later.set_type == set.set_type {
                    later.values.weight_grams =
                        later.values.weight_grams.or(set.values.weight_grams);
                }
            }
            let next =
                turn(state, r, set_id).or_else(|| next_undone(state, flat_index(state, r) + s));
            state.current_set = next.or(Some(set_id));
            // Any earlier rest is over once another set has been done.
            state.rest = (set.rest_s > 0 && next.is_some()).then(|| Rest {
                ends_at_ms: now_ms.saturating_add(set.rest_s.saturating_mul(1000)),
                full_s: set.rest_s,
                after_set: set_id,
            });
            Ok(())
        })
    }

    /// How the first set of a new exercise felt: its working sets still to come take one step more
    /// or less than it, by the step chosen for the exercise. Said twice, it is the later word that
    /// holds. Where nothing is asked, nothing changes.
    pub fn first_feel(&mut self, workout_exercise_id: i64, feel: Feel) -> Result<Workout> {
        self.change(|db, state| {
            let r = find_row(state, workout_exercise_id)?;
            let row = &mut state.rows[r];
            let kind = catalog::get(db, &row.exercise_id)?.kind;
            let last = history::last_time(db, &row.exercise_id, row.section)?;
            let Some(first) = first_weight(row, kind, &last) else {
                return Ok(());
            };
            let settings = settings::get(db)?;
            let chosen = settings.weight_steps.get(&row.exercise_id).copied();
            // With help, more to do is less of it.
            let more = kind != Kind::BodyweightAssisted;
            let step = |up| offer::stepped_weight(first, settings.pounds, chosen, up);
            let next = match feel {
                Feel::TooLight => step(more),
                Feel::AboutRight => first,
                Feel::TooHeavy => step(!more),
            };
            // A step that would leave nothing to lift is not taken.
            let next = if next > 0 { next } else { first };
            for set in &mut row.sets {
                if set.done_at_ms.is_none() && offer::is_working(set.set_type) {
                    set.values.weight_grams = Some(next);
                }
            }
            Ok(())
        })
    }

    pub fn undo_set(&mut self, set_id: i64) -> Result<Workout> {
        self.change(|_, state| {
            let (r, s) = find_set(state, set_id)?;
            state.rows[r].sets[s].done_at_ms = None;
            if state.rest.is_some_and(|rest| rest.after_set == set_id) {
                state.rest = None;
            }
            state.current_set = Some(set_id);
            Ok(())
        })
    }

    pub fn select_set(&mut self, set_id: i64) -> Result<Workout> {
        self.change(|_, state| {
            let (r, _) = find_set(state, set_id)?;
            state.rows[r].skipped = false;
            state.current_set = Some(set_id);
            Ok(())
        })
    }

    /// Copies the row above; the first set of an exercise comes from last time.
    pub fn add_set(&mut self, workout_exercise_id: i64) -> Result<Workout> {
        self.change(|db, state| {
            let r = find_row(state, workout_exercise_id)?;
            let set = match state.rows[r].sets.last().cloned() {
                Some(above) => SetRow {
                    id: state.new_id(),
                    done_at_ms: None,
                    plan_set: None,
                    ..above
                },
                None => {
                    let id = &state.rows[r].exercise_id;
                    let last = history::last_time(db, id, state.rows[r].section)?;
                    let before = sets_before(state, r, id, state.rows[r].section);
                    let place = offer::place(&before, SetType::Normal);
                    let values = last.for_set(SetType::Normal, place).cloned();
                    new_set(state, values.unwrap_or_default(), settings::get(db)?.rest_s)
                }
            };
            let id = set.id;
            state.rows[r].sets.push(set);
            select_if_idle(state, Some(id));
            Ok(())
        })
    }

    pub fn remove_set(&mut self, set_id: i64) -> Result<Workout> {
        self.change(|_, state| {
            let (r, s) = find_set(state, set_id)?;
            let from = flat_index(state, r) + s;
            let removed = state.rows[r].sets.remove(s);
            forget_sets(state, &[removed], from);
            Ok(())
        })
    }

    /// More or less rest. More of a rest that is over already counts from now, and what is left of
    /// one is never more than all of it, whatever the clock did.
    pub fn change_rest(&mut self, delta_s: i64, now_ms: i64) -> Result<Workout> {
        self.change(|_, state| {
            state.rest = state.rest.and_then(|rest| {
                let latest = now_ms.saturating_add(rest.full_s.saturating_mul(1000));
                let end = rest.ends_at_ms.min(latest);
                let over = delta_s > 0 && end <= now_ms;
                let from = if over { now_ms } else { end };
                let ends_at_ms = from.saturating_add(delta_s.saturating_mul(1000));
                let full_s = match delta_s {
                    _ if over => delta_s,
                    1.. => rest.full_s.saturating_add(delta_s),
                    _ => rest.full_s,
                };
                let left_s = ends_at_ms.saturating_sub(now_ms).saturating_add(999) / 1000;
                (ends_at_ms > now_ms).then(|| Rest {
                    ends_at_ms,
                    full_s: full_s.max(left_s),
                    ..rest
                })
            });
            Ok(())
        })
    }

    /// Starts the clock of a set with a time. A rest that is running ends.
    pub fn start_hold(&mut self, set_id: i64, second_side: bool, now_ms: i64) -> Result<Workout> {
        self.change(|_, state| {
            let (r, s) = find_set(state, set_id)?;
            let row = &mut state.rows[r];
            let set = &row.sets[s];
            ensure!(set.done_at_ms.is_none(), "That set is done already");
            let full_s = set.values.duration_s.filter(|&s| s > 0);
            let full_s = full_s.context("Enter a time first")?;
            row.skipped = false;
            state.current_set = Some(set_id);
            state.rest = None;
            state.hold = Some(Hold {
                set_id,
                ends_at_ms: now_ms.saturating_add(full_s.saturating_mul(1000)),
                full_s,
                second_side,
            });
            Ok(())
        })
    }

    /// Back without counting the set.
    pub fn stop_hold(&mut self) -> Result<Workout> {
        self.change(|_, state| {
            state.hold = None;
            Ok(())
        })
    }

    /// The note on one exercise of this workout.
    pub fn set_note(&mut self, workout_exercise_id: i64, note: String) -> Result<Workout> {
        self.change(|_, state| {
            let r = find_row(state, workout_exercise_id)?;
            state.rows[r].notes = note.trim().to_string();
            Ok(())
        })
    }

    /// Takes today's note away, and keeps the earlier ones from coming along again.
    pub fn clear_note(&mut self, workout_exercise_id: i64) -> Result<Workout> {
        self.change(|db, state| {
            let r = find_row(state, workout_exercise_id)?;
            let row = &mut state.rows[r];
            row.notes.clear();
            settings::clear_note(db, &row.exercise_id, state.started_ms)
        })
    }

    pub fn skip_rest(&mut self) -> Result<Workout> {
        self.change(|_, state| {
            state.rest = None;
            Ok(())
        })
    }

    /// Leaves a whole part out for today, or brings it back. Nothing is removed, so finishing
    /// does not take it out of the routine.
    pub fn skip_part(&mut self, section: Section, skipped: bool) -> Result<Workout> {
        self.change(|_, state| {
            for row in &mut state.rows {
                if row.section == section {
                    row.skipped = skipped && row.sets.iter().any(|s| s.done_at_ms.is_none());
                }
            }
            let start = state.rows.iter().position(|r| r.section == section);
            let from = start.map_or(0, |row| flat_index(state, row));
            after_skipping(state, from, skipped);
            Ok(())
        })
    }

    /// The same for one exercise. What is done of it stays.
    pub fn skip_exercise(&mut self, workout_exercise_id: i64, skipped: bool) -> Result<Workout> {
        self.change(|_, state| {
            let r = find_row(state, workout_exercise_id)?;
            let row = &mut state.rows[r];
            row.skipped = skipped && row.sets.iter().any(|s| s.done_at_ms.is_none());
            after_skipping(state, flat_index(state, r), skipped);
            Ok(())
        })
    }

    /// Back from a done set that was opened again: to `back`, where one was, if it is still to do,
    /// else to the first that is. With nothing left, it stays. A rest goes on.
    pub fn leave_done_set(&mut self, back: Option<i64>) -> Result<Workout> {
        self.change(|_, state| {
            let back = back.filter(|&id| todo(state).any(|(_, open, set)| open && set == id));
            if let Some(next) = back.or_else(|| first_undone(state)) {
                state.current_set = Some(next);
            }
            Ok(())
        })
    }

    pub fn add_exercises(&mut self, exercise_ids: Vec<String>) -> Result<Workout> {
        self.change(|db, state| {
            let rest_s = settings::get(db)?.rest_s;
            let mut first = None;
            // At the end of the workout, before any stretching.
            let start = state
                .rows
                .iter()
                .position(|r| r.section == Section::Stretch)
                .unwrap_or(state.rows.len());
            for (i, exercise_id) in exercise_ids.into_iter().enumerate() {
                let at = start + i;
                catalog::get(db, &exercise_id)?;
                let sets: Vec<SetRow> = (0..3)
                    .map(|_| new_set(state, Values::default(), rest_s))
                    .collect();
                first = first.or(sets.first().map(|s| s.id));
                let row = ExerciseRow {
                    id: state.new_id(),
                    slot: next_slot(state),
                    planned_exercise_id: exercise_id.clone(),
                    exercise_id,
                    plan_index: None,
                    notes: String::new(),
                    alternatives: Vec::new(),
                    section: Section::Workout,
                    skipped: false,
                    sets,
                };
                state.rows.insert(at, row);
                refill(db, state, at)?;
            }
            select_if_idle(state, first);
            Ok(())
        })
    }

    pub fn remove_exercise(&mut self, workout_exercise_id: i64) -> Result<Workout> {
        self.change(|_, state| {
            let r = find_row(state, workout_exercise_id)?;
            let from = flat_index(state, r);
            let removed = state.rows.remove(r);
            forget_sets(state, &removed.sets, from);
            Ok(())
        })
    }

    pub fn move_exercise(&mut self, workout_exercise_id: i64, to_index: usize) -> Result<Workout> {
        self.change(|_, state| {
            let r = find_row(state, workout_exercise_id)?;
            let row = state.rows.remove(r);
            // Within its own part.
            let first = state
                .rows
                .iter()
                .filter(|x| x.section < row.section)
                .count();
            let last = state
                .rows
                .iter()
                .filter(|x| x.section <= row.section)
                .count();
            state.rows.insert(to_index.clamp(first, last), row);
            Ok(())
        })
    }

    /// A permanent change: the plan now holds a different exercise here.
    pub fn replace_exercise(
        &mut self,
        workout_exercise_id: i64,
        exercise_id: String,
    ) -> Result<Workout> {
        self.change(|db, state| {
            let r = find_row(state, workout_exercise_id)?;
            catalog::get(db, &exercise_id)?;
            if state.rows[r].exercise_id == exercise_id {
                return Ok(());
            }
            if state.rows[r].sets.iter().any(|s| s.done_at_ms.is_some()) {
                bail!("Sets are already done here. Use Swap, or Remove the exercise");
            }
            // Its own slot, in case it was sharing one after a swap.
            let slot = next_slot(state);
            let row = &mut state.rows[r];
            row.slot = slot;
            row.alternatives.retain(|a| *a != exercise_id);
            row.planned_exercise_id = exercise_id.clone();
            row.exercise_id = exercise_id;
            row.plan_index = None;
            row.sets.iter_mut().for_each(|s| s.plan_set = None);
            refill(db, state, r)
        })
    }

    /// For today only. Done sets stay with the exercise they were done on.
    pub fn swap_exercise(
        &mut self,
        workout_exercise_id: i64,
        exercise_id: String,
    ) -> Result<Workout> {
        self.change(|db, state| {
            let mut r = find_row(state, workout_exercise_id)?;
            catalog::get(db, &exercise_id)?;
            if state.rows[r].exercise_id == exercise_id {
                return Ok(());
            }
            let done = |s: &SetRow| s.done_at_ms.is_some();
            if !state.rows[r].sets.is_empty() && state.rows[r].sets.iter().all(done) {
                bail!("Every set here is done already. Add a set or another exercise");
            }
            if state.rows[r].sets.iter().any(done) {
                let mut rest_of_it = state.rows[r].clone();
                rest_of_it.id = state.new_id();
                rest_of_it.sets.retain(|s| s.done_at_ms.is_none());
                state.rows[r].sets.retain(|s| s.done_at_ms.is_some());
                r += 1;
                state.rows.insert(r, rest_of_it);
            }
            // A note is about its exercise: only the plan's own note comes back with it.
            let row = &state.rows[r];
            let own = row
                .plan_index
                .filter(|_| exercise_id == row.planned_exercise_id);
            let note = own.and_then(|i| state.plan.as_ref()?.exercises.get(i));
            state.rows[r].notes = note.map(|e| e.notes.clone()).unwrap_or_default();
            state.rows[r].exercise_id = exercise_id;
            refill(db, state, r)?;
            // Swapped back part-way: join the two halves again.
            if r > 0
                && state.rows[r - 1].slot == state.rows[r].slot
                && state.rows[r - 1].exercise_id == state.rows[r].exercise_id
            {
                let half = state.rows.remove(r);
                state.rows[r - 1].sets.extend(half.sets);
            }
            Ok(())
        })
    }
}
