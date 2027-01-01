//! Weeks: seven slots from Monday, each a routine or rest, and what happened on their days.
//!
//! Local dates are never worked out here. The app passes them as `YYYY-MM-DD`, which sorts as text,
//! and passes the instants at which local days and weeks start.
use std::collections::{BTreeMap, BTreeSet, HashMap};

use anyhow::{ensure, Context};
use rusqlite::{params, Connection, OptionalExtension};

use crate::{
    catalog, plans, routines, settings, AppDate, DateChange, DayPlan, DoneWorkout, LowGroup,
    NextDay, Removed, Result, Routine, RoutineExercise, Section, SetType, Store, Week,
    WeekOverview,
};

pub(crate) const DAYS: usize = 7;

pub(crate) fn is_date(date: &str) -> bool {
    let number = |from: usize, to: usize| -> Option<u32> {
        let digits = date.get(from..to)?;
        digits.bytes().all(|b| b.is_ascii_digit()).then_some(())?;
        digits.parse().ok()
    };
    date.len() == 10
        && date.as_bytes()[4] == b'-'
        && date.as_bytes()[7] == b'-'
        && number(0, 4).is_some()
        && number(5, 7).is_some_and(|month| (1..=12).contains(&month))
        && number(8, 10).is_some_and(|day| (1..=31).contains(&day))
}

fn check_date(date: &str) -> Result<()> {
    ensure!(is_date(date), "That date is not valid");
    Ok(())
}

fn increasing<T: PartialOrd>(list: &[T]) -> bool {
    list.windows(2).all(|pair| pair[0] < pair[1])
}

pub(crate) fn all(db: &Connection) -> Result<Vec<Week>> {
    let mut slots =
        db.prepare("SELECT day, routine_id FROM week_days WHERE week_id = ?1 ORDER BY day")?;
    let mut statement =
        db.prepare("SELECT id, name, active_since IS NOT NULL FROM weeks ORDER BY id")?;
    let weeks = statement.query_map([], |r| {
        Ok(Week {
            id: r.get(0)?,
            name: r.get(1)?,
            days: vec![None; DAYS],
            active: r.get(2)?,
        })
    })?;
    weeks
        .map(|week| {
            let mut week = week?;
            let found = slots.query_map([week.id], |r| Ok((r.get(0)?, r.get(1)?)))?;
            for slot in found {
                let (day, routine): (u8, i64) = slot?;
                week.days[usize::from(day)] = Some(routine);
            }
            Ok(week)
        })
        .collect()
}

/// Inserts (id 0) an inactive week, or changes the name and slots of the one with that id. Run it in
/// a transaction.
pub(crate) fn write(db: &Connection, week: &Week) -> Result<i64> {
    let name = week.name.trim();
    ensure!(!name.is_empty(), "Give the plan a name");
    ensure!(week.days.len() == DAYS, "A plan has {DAYS} days");
    let id = if week.id == 0 {
        db.execute("INSERT INTO weeks (name) VALUES (?1)", [name])?;
        db.last_insert_rowid()
    } else {
        let changed = db.execute(
            "UPDATE weeks SET name = ?1 WHERE id = ?2",
            params![name, week.id],
        )?;
        ensure!(changed == 1, "That plan does not exist");
        week.id
    };
    db.execute("DELETE FROM week_days WHERE week_id = ?1", [id])?;
    for (day, routine) in (0u8..).zip(&week.days) {
        let Some(routine) = routine else { continue };
        ensure!(
            routines::find(db, *routine)?.is_some(),
            "That workout does not exist"
        );
        db.execute(
            "INSERT INTO week_days (week_id, day, routine_id) VALUES (?1, ?2, ?3)",
            params![id, day, routine],
        )?;
    }
    Ok(id)
}

/// Makes a week the active one from `today` on. Changes to single dates from then on were made for
/// the week it replaces, so they go. Using the active week again changes nothing. Run it in a
/// transaction.
fn activate(db: &Connection, id: i64, today: &str) -> Result<()> {
    check_date(today)?;
    let since: Option<String> = db
        .query_row("SELECT active_since FROM weeks WHERE id = ?1", [id], |r| {
            r.get(0)
        })
        .optional()?
        .context("That plan does not exist")?;
    if since.is_none() {
        db.execute("UPDATE weeks SET active_since = NULL", [])?;
        db.execute(
            "UPDATE weeks SET active_since = ?1 WHERE id = ?2",
            params![today, id],
        )?;
        db.execute("DELETE FROM day_changes WHERE date >= ?1", [today])?;
    }
    settings::set_welcomed(db)
}

/// Puts on a date what the app itself decided: not a change somebody made. Run it in a
/// transaction, with a routine that is there.
fn app_date(db: &Connection, date: &str, routine_id: i64) -> Result<()> {
    db.execute(
        "INSERT INTO day_changes (date, routine_id, app_routine_id) VALUES (?1, ?2, ?2)",
        params![date, routine_id],
    )?;
    Ok(())
}

/// A date nobody changed: it holds what the app put there.
const APPS: &str = "(app_routine_id IS NOT NULL AND routine_id IS app_routine_id)";

/// Takes the app's own dates back, from `from` on, as their week is no more. What somebody changed
/// stays, and undoing it now goes back to the week. Run it in a transaction.
fn forget_app_dates(db: &Connection, from: &str) -> Result<()> {
    db.execute(
        &format!("DELETE FROM day_changes WHERE date >= ?1 AND {APPS}"),
        [from],
    )?;
    db.execute(
        "UPDATE day_changes SET app_routine_id = NULL WHERE date >= ?1",
        [from],
    )?;
    Ok(())
}

/// Whether the two weeks have workouts of the same names on the same days.
fn same_workouts(db: &Connection, a: &[Option<i64>], b: &[Option<i64>]) -> Result<bool> {
    let name = |id: Option<i64>| -> Result<Option<String>> {
        let routine = id.map(|id| routines::find(db, id)).transpose()?;
        Ok(routine.flatten().map(|r| r.name))
    };
    for (a, b) in a.iter().zip(b) {
        if name(*a)? != name(*b)? {
            return Ok(false);
        }
    }
    Ok(true)
}

/// The app's own dates from `today` on, moved along to what now stands for their workouts. A date
/// somebody changed keeps what they put there. Run it in a transaction.
fn carry_app_dates(
    db: &Connection,
    before: &[Option<i64>],
    after: &[Option<i64>],
    today: &str,
) -> Result<()> {
    let moved: BTreeMap<i64, i64> = before
        .iter()
        .zip(after)
        .filter_map(|(a, b)| Some(((*a)?, (*b)?)))
        .filter(|(a, b)| a != b)
        .collect();
    for (from, to) in moved {
        db.execute(
            "UPDATE day_changes SET routine_id = ?2
             WHERE date >= ?3 AND routine_id = ?1 AND app_routine_id = ?1",
            params![from, to, today],
        )?;
        db.execute(
            "UPDATE day_changes SET app_routine_id = ?2 WHERE date >= ?3 AND app_routine_id = ?1",
            params![from, to, today],
        )?;
    }
    Ok(())
}

/// What changing the days of the week in use `id` from `today` on takes away.
fn removed_from(db: &Connection, id: i64, today: &str) -> Result<Option<Removed>> {
    let since: Option<String> =
        db.query_row("SELECT active_since FROM weeks WHERE id = ?1", [id], |r| {
            r.get(0)
        })?;
    let Some(since) = since else { return Ok(None) };
    let mut found = db.prepare(
        "SELECT date, routine_id, app_routine_id FROM day_changes
         WHERE date >= ?1 AND app_routine_id IS NOT NULL ORDER BY date",
    )?;
    let dates = found
        .query_map([today], |r| {
            Ok(AppDate {
                date: r.get(0)?,
                routine_id: r.get(1)?,
                app_routine_id: r.get(2)?,
            })
        })?
        .collect::<rusqlite::Result<_>>()?;
    Ok(Some(Removed { since, dates }))
}

/// Writes back what [`removed_from`] found. A date somebody has changed or taken back since keeps
/// what they chose.
fn put_back(db: &Connection, id: i64, removed: Removed) -> Result<()> {
    db.execute(
        "UPDATE weeks SET active_since = ?1 WHERE id = ?2",
        params![removed.since, id],
    )?;
    for date in removed.dates {
        // A workout deleted since is not brought back.
        if routines::find(db, date.app_routine_id)?.is_none() {
            continue;
        }
        if date.routine_id == Some(date.app_routine_id) {
            db.execute(
                "INSERT INTO day_changes (date, routine_id, app_routine_id) VALUES (?1, ?2, ?2)
                 ON CONFLICT (date) DO UPDATE SET app_routine_id = ?2 WHERE app_routine_id IS NULL",
                params![date.date, date.app_routine_id],
            )?;
        } else {
            // Somebody's own change: only what it goes back to was taken.
            db.execute(
                "UPDATE day_changes SET app_routine_id = ?2
                 WHERE date = ?1 AND app_routine_id IS NULL",
                params![date.date, date.app_routine_id],
            )?;
        }
    }
    Ok(())
}

/// Writes the week. A changed week in use counts from `today`. Run it in a transaction.
fn put(db: &Connection, week: &Week, today: &str, keep_order: bool) -> Result<i64> {
    let before = all(db)?.into_iter().find(|w| w.id == week.id);
    let id = write(db, week)?;
    if let Some(before) = before.filter(|w| w.active && w.days != week.days) {
        if keep_order && same_workouts(db, &before.days, &week.days)? {
            carry_app_dates(db, &before.days, &week.days, today)?;
        } else {
            forget_app_dates(db, today)?;
        }
        db.execute(
            "UPDATE weeks SET active_since = ?1 WHERE id = ?2",
            params![today, id],
        )?;
    }
    settings::set_welcomed(db)?;
    Ok(id)
}

/// What to do on one date instead of what the week says. Run it in a transaction.
fn change_date(db: &Connection, date: &str, routine_id: Option<i64>) -> Result<()> {
    check_date(date)?;
    if let Some(id) = routine_id {
        ensure!(
            routines::find(db, id)?.is_some(),
            "That workout does not exist"
        );
    }
    db.execute(
        "INSERT INTO day_changes (date, routine_id) VALUES (?1, ?2)
         ON CONFLICT (date) DO UPDATE SET routine_id = ?2",
        params![date, routine_id],
    )?;
    Ok(())
}

/// The muscles a routine gives four working sets or more as the main one, core aside.
fn hard(db: &Connection, id: i64) -> Result<BTreeSet<String>> {
    let mut sets: HashMap<String, usize> = HashMap::new();
    let exercises = routines::find(db, id)?.map(|r| r.exercises);
    for entry in exercises.into_iter().flatten() {
        let exercise = catalog::get(db, &entry.exercise_id)?;
        if entry.section != Section::Workout || !catalog::is_strength(&exercise.id, exercise.kind) {
            continue;
        }
        let working = entry.sets.iter().filter(|s| s.set_type != SetType::WarmUp);
        if let Some(muscle) = catalog::main_muscle(&exercise.muscles) {
            *sets.entry(muscle.to_string()).or_default() += working.count();
        }
    }
    Ok(sets
        .into_iter()
        .filter(|(muscle, count)| *count >= 4 && !["Core", "Obliques"].contains(&muscle.as_str()))
        .map(|(muscle, _)| muscle)
        .collect())
}

/// A first week taken into use on day `from` begins with its first workout: the days left take the
/// workouts in order. Gives those that differ from the week, or none when that would put hard work
/// for one muscle on two days in a row, up to the Monday after.
fn from_the_start(db: &Connection, days: &[Option<i64>], from: usize) -> Result<Vec<(usize, i64)>> {
    let mut order = days.iter().flatten().copied();
    let mut left = days.to_vec();
    for slot in left[from..].iter_mut().filter(|slot| slot.is_some()) {
        *slot = order.next();
    }
    let changed: Vec<(usize, i64)> = (from..DAYS)
        .filter_map(|i| left[i].filter(|_| left[i] != days[i]).map(|id| (i, id)))
        .collect();
    if changed.is_empty() {
        return Ok(changed);
    }
    let mut before = BTreeSet::new();
    for slot in left[from..].iter().chain(&days[..1]) {
        let now = match slot {
            Some(id) => hard(db, *id)?,
            None => BTreeSet::new(),
        };
        if !now.is_disjoint(&before) {
            return Ok(Vec::new());
        }
        before = now;
    }
    Ok(changed)
}

/// Adds the routines of a plan and an inactive week of them, unless just these are there already.
/// Each day is an index into `routines`, or rest. Run it in a transaction.
fn plan_week(
    db: &Connection,
    name: String,
    routines: Vec<Routine>,
    days: Vec<Option<u32>>,
) -> Result<i64> {
    let ids = plans::add_missing(db, routines)?;
    let days = days
        .into_iter()
        .map(|day| {
            day.map(|i| {
                let id = ids.get(i as usize);
                id.copied().context("That day has no workout in the plan")
            })
            .transpose()
        })
        .collect::<Result<Vec<_>>>()?;
    let same = all(db)?
        .into_iter()
        .find(|w| w.name == name.trim() && w.days == days);
    if let Some(same) = same {
        return Ok(same.id);
    }
    let week = Week {
        id: 0,
        name,
        days,
        active: false,
    };
    write(db, &week)
}

/// What the day `day` shows of the finished workout `id`.
fn done_workout(db: &Connection, day: u8, id: i64) -> Result<DoneWorkout> {
    let (name, started_ms, ended_ms, sets) = db
        .prepare_cached(
            "SELECT name, started_ms, ended_ms,
                    (SELECT count(s.done_at_ms) FROM workout_exercises e
                     JOIN workout_sets s ON s.workout_exercise_id = e.id
                     WHERE e.workout_id = w.id AND e.section = '\"Workout\"'
                         AND s.set_type <> '\"WarmUp\"')
             FROM workouts w WHERE id = ?1",
        )?
        .query_row([id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))?;
    let picture = db
        .prepare_cached(
            "SELECT ifnull(x.clip_id, x.id) FROM workout_exercises e
             JOIN exercises x ON x.id = e.exercise_id
             WHERE e.workout_id = ?1
             ORDER BY e.section <> '\"Workout\"', e.position, e.id LIMIT 1",
        )?
        .query_row([id], |r| r.get(0))
        .optional()?;
    Ok(DoneWorkout {
        day,
        id,
        name,
        started_ms,
        ended_ms,
        sets,
        picture,
    })
}

/// Whether a finished workout does a planned day and counts for weeks in a row: a set of its
/// workout part was done that is not a warm-up set, or it has no such part, as stretches alone. A
/// warm-up or a stretch done of a workout that had one is kept in history only.
pub(crate) const TRAINED: &str = "(EXISTS (SELECT 1 FROM workout_exercises e
    JOIN workout_sets s ON s.workout_exercise_id = e.id
    WHERE e.workout_id = workouts.id AND e.section = '\"Workout\"' AND s.done_at_ms IS NOT NULL
    AND s.set_type <> '\"WarmUp\"')
    OR NOT EXISTS (SELECT 1 FROM workout_exercises e
    WHERE e.workout_id = workouts.id AND e.section = '\"Workout\"'))";

/// The earliest finished workout that started in `[from_ms, to_ms)`.
fn first_done(db: &Connection, from_ms: i64, to_ms: i64) -> Result<Option<i64>> {
    Ok(db
        .prepare_cached(&format!(
            "SELECT id FROM workouts
             WHERE ended_ms IS NOT NULL AND started_ms >= ?1 AND started_ms < ?2 AND {TRAINED}
             ORDER BY started_ms, id LIMIT 1"
        ))?
        .query_row([from_ms, to_ms], |r| r.get(0))
        .optional()?)
}

/// The earliest finished workout of `routine` that started in `[from_ms, to_ms)`.
fn first_of(db: &Connection, routine: i64, from_ms: i64, to_ms: i64) -> Result<Option<i64>> {
    Ok(db
        .prepare_cached(&format!(
            "SELECT id FROM workouts
             WHERE routine_id = ?1 AND ended_ms IS NOT NULL
               AND started_ms >= ?2 AND started_ms < ?3 AND {TRAINED}
             ORDER BY started_ms, id LIMIT 1"
        ))?
        .query_row([routine, from_ms, to_ms], |r| r.get(0))
        .optional()?)
}

/// A missed day is made up by its routine, finished on a later day up to today. A workout counts
/// for the day it was done on if that day plans its routine, and never counts twice.
fn take_off_made_up(
    db: &Connection,
    day_starts_ms: &[i64],
    today: u8,
    days: &mut [DayPlan],
) -> Result<()> {
    let mut statement = db.prepare(&format!(
        "SELECT routine_id FROM workouts
         WHERE ended_ms IS NOT NULL AND routine_id IS NOT NULL
           AND started_ms >= ?1 AND started_ms < ?2 AND {TRAINED}"
    ))?;
    // The day and routine of each workout that its own day has no use for.
    let mut spare: Vec<(u8, i64)> = Vec::new();
    for day in days.iter().filter(|d| d.day <= today) {
        let at = usize::from(day.day);
        let mut planned = day.routine_id;
        let found =
            statement.query_map([day_starts_ms[at], day_starts_ms[at + 1]], |r| r.get(0))?;
        for routine in found {
            let routine = routine?;
            if planned == Some(routine) {
                planned = None;
            } else {
                spare.push((day.day, routine));
            }
        }
    }
    // Oldest first, so the most days are made up.
    for day in days.iter_mut().filter(|d| d.missed) {
        let found = spare
            .iter()
            .position(|&(on, routine)| on > day.day && Some(routine) == day.routine_id);
        if let Some(i) = found {
            spare.remove(i);
            day.missed = false;
            day.made_up = true;
        }
    }
    Ok(())
}

/// The sets the days of one week plan for each part of the body, and for each day the parts it
/// trains and the name of its routine.
#[allow(clippy::type_complexity)]
pub(crate) fn plan_of(
    db: &Connection,
    days: &[DayPlan],
) -> Result<(
    BTreeMap<&'static str, i64>,
    Vec<(Vec<&'static str>, Option<String>)>,
)> {
    // The sets each day of this week plans for each group.
    let mut trains = Vec::with_capacity(DAYS);
    let mut planned: BTreeMap<&'static str, i64> = BTreeMap::new();
    for day in days {
        let routine = match day.routine_id {
            Some(id) => routines::find(db, id)?,
            None => None,
        };
        let mut groups = Vec::new();
        let work = |r: &&RoutineExercise| r.section == Section::Workout;
        for entry in routine.iter().flat_map(|r| &r.exercises).filter(work) {
            let exercise = catalog::get(db, &entry.exercise_id)?;
            if !catalog::is_strength(&exercise.id, exercise.kind) {
                continue;
            }
            let group = catalog::main_muscle(&exercise.muscles).and_then(catalog::group_of);
            let sets = entry
                .sets
                .iter()
                .filter(|s| s.set_type != SetType::WarmUp)
                .count() as i64;
            if let Some(group) = group.filter(|_| sets > 0) {
                *planned.entry(group).or_default() += sets;
                groups.push(group);
            }
        }
        trains.push((groups, routine.map(|r| r.name)));
    }
    Ok((planned, trains))
}

impl Store {
    pub fn weeks(&self) -> Result<Vec<Week>> {
        all(&self.db)
    }

    /// Saves a week without making it active; `week.active` is not looked at. Changing the days of
    /// the active week counts missed days from `today` on, so an edit never adds some in the past.
    pub fn save_week(&mut self, week: Week, today: String) -> Result<i64> {
        self.put_week(week, today, false)
    }

    /// The same for a trainer's week: where only the exercises changed, a first week keeps the
    /// order it began in.
    pub(crate) fn save_trainers_week(&mut self, week: Week, today: String) -> Result<i64> {
        self.put_week(week, today, true)
    }

    fn put_week(&mut self, week: Week, today: String, keep_order: bool) -> Result<i64> {
        check_date(&today)?;
        let tx = self.db.savepoint()?;
        let id = put(&tx, &week, &today, keep_order)?;
        tx.commit()?;
        Ok(id)
    }

    /// Saves a changed plan as [`Store::save_week`] does, and hands back what that took away, for
    /// [`Store::undo_week`]. None when nothing but the plan changed.
    pub fn change_week(&mut self, week: Week, today: String) -> Result<Option<Removed>> {
        check_date(&today)?;
        let tx = self.db.savepoint()?;
        let before = all(&tx)?.into_iter().find(|w| w.id == week.id);
        let mut removed = None;
        if before.is_some_and(|w| w.active && w.days != week.days) {
            removed = removed_from(&tx, week.id, &today)?;
        }
        put(&tx, &week, &today, false)?;
        tx.commit()?;
        Ok(removed)
    }

    /// Takes back the change from `before` to `after`: only the days it touched, and the name if it
    /// changed it, so that what came in between stays. When nothing did, also what `removed` holds.
    /// False, with nothing done, when one of those days has something else by now, or its workout
    /// is deleted.
    pub fn undo_week(
        &mut self,
        before: Week,
        after: Week,
        removed: Option<Removed>,
        today: String,
    ) -> Result<bool> {
        check_date(&today)?;
        let tx = self.db.savepoint()?;
        let Some(now) = all(&tx)?.into_iter().find(|w| w.id == before.id) else {
            return Ok(false);
        };
        let mut back = now.clone();
        for (day, slot) in back.days.iter_mut().enumerate() {
            let (was, made) = (before.days.get(day), after.days.get(day));
            if was == made {
                continue;
            }
            let there = match was.copied().flatten() {
                Some(id) => routines::find(&tx, id)?.is_some(),
                None => true,
            };
            if now.days.get(day) != made || !there {
                return Ok(false);
            }
            *slot = was.copied().flatten();
        }
        if before.name != after.name && now.name == after.name {
            back.name = before.name;
        }
        put(&tx, &back, &today, false)?;
        if let Some(removed) = removed.filter(|_| now.active && now.days == after.days) {
            put_back(&tx, now.id, removed)?;
        }
        tx.commit()?;
        Ok(true)
    }

    pub fn use_week(&mut self, id: i64, today: String) -> Result<()> {
        let tx = self.db.savepoint()?;
        activate(&tx, id, &today)?;
        tx.commit()?;
        Ok(())
    }

    /// Its routines stay. Deleting the active week leaves none active.
    pub fn delete_week(&mut self, id: i64) -> Result<()> {
        let tx = self.db.savepoint()?;
        if all(&tx)?.iter().any(|w| w.id == id && w.active) {
            forget_app_dates(&tx, "")?;
        }
        let changed = tx.execute("DELETE FROM weeks WHERE id = ?1", [id])?;
        ensure!(changed == 1, "That plan does not exist");
        tx.commit()?;
        Ok(())
    }

    /// Adds the routines of a plan and makes a week of them, active from `today`: all or nothing.
    /// Each day is an index into `routines`, or rest. `week` is the seven dates of this calendar
    /// week. With nothing trained yet, it begins with its first workout.
    pub fn use_plan_week(
        &mut self,
        name: String,
        routines: Vec<Routine>,
        days: Vec<Option<u32>>,
        week: Vec<String>,
        today: String,
    ) -> Result<i64> {
        let at = week.iter().position(|d| *d == today);
        let at = at.filter(|_| week.len() == DAYS && week.iter().all(|d| is_date(d)));
        let at = at.context("The dates of the week are not valid")?;
        let tx = self.db.transaction()?;
        let first: bool = tx.query_row("SELECT NOT EXISTS (SELECT 1 FROM workouts)", [], |r| {
            r.get(0)
        })?;
        let id = plan_week(&tx, name, routines, days)?;
        // It starts today, also when it is the one in use already.
        tx.execute("UPDATE weeks SET active_since = NULL", [])?;
        activate(&tx, id, &today)?;
        if first {
            let saved = all(&tx)?.into_iter().find(|w| w.id == id);
            let saved = saved.context("That plan does not exist")?;
            for (day, routine) in from_the_start(&tx, &saved.days, at)? {
                app_date(&tx, &week[day], routine)?;
            }
        }
        tx.commit()?;
        Ok(id)
    }

    /// The same without taking it into use: the week in use and the changed dates stay.
    pub fn save_plan_week(
        &mut self,
        name: String,
        routines: Vec<Routine>,
        days: Vec<Option<u32>>,
    ) -> Result<i64> {
        let tx = self.db.transaction()?;
        let id = plan_week(&tx, name, routines, days)?;
        settings::set_welcomed(&tx)?;
        tx.commit()?;
        Ok(id)
    }

    /// One calendar week with what the Today page needs about it. Takes what `week_view` takes,
    /// and the seven dates of the week after, whose days can be next.
    pub fn week_overview(
        &self,
        day_starts_ms: Vec<i64>,
        dates: Vec<String>,
        next_dates: Vec<String>,
        today: u8,
    ) -> Result<WeekOverview> {
        ensure!(usize::from(today) < dates.len(), "Today is not in the week");
        let now = dates[usize::from(today)].clone();
        self.week_overview_seen(day_starts_ms, dates, next_dates, today, now)
    }

    /// The same seen on another day than `today`, as the week of an earlier workout is: `now` is
    /// the date it really is.
    pub fn week_overview_seen(
        &self,
        day_starts_ms: Vec<i64>,
        dates: Vec<String>,
        next_dates: Vec<String>,
        today: u8,
        now: String,
    ) -> Result<WeekOverview> {
        check_date(&now)?;
        let days = self.days_of(day_starts_ms, dates, today, Some(now))?;
        ensure!(
            next_dates.len() == DAYS
                && next_dates.iter().all(|d| is_date(d))
                && increasing(&next_dates)
                && days[DAYS - 1].date < next_dates[0],
            "The dates of the week after are not valid"
        );
        let coming = self
            .db
            .prepare_cached(&format!(
                "SELECT date, routine_id FROM day_changes WHERE date > ?1 AND NOT {APPS}
                 ORDER BY date"
            ))?
            .query_map([&days[usize::from(today)].date], |r| {
                Ok(DateChange {
                    date: r.get(0)?,
                    routine_id: r.get(1)?,
                })
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        let week = all(&self.db)?.into_iter().find(|w| w.active);
        let ids: BTreeSet<i64> = days
            .iter()
            .filter_map(|d| d.routine_id)
            .chain(week.iter().flat_map(|w| w.days.iter().flatten().copied()))
            .chain(coming.iter().filter_map(|c| c.routine_id))
            .collect();
        let mut used = Vec::with_capacity(ids.len());
        for &id in &ids {
            used.extend(routines::find(&self.db, id)?);
        }
        let there = |id: Option<i64>| id.filter(|id| used.iter().any(|r| r.id == *id));
        let next = (0..DAYS)
            .map(|from| {
                (1..=DAYS).find_map(|ahead| {
                    let day = (from + ahead) % DAYS;
                    let this_week = from + ahead < DAYS;
                    let planned = if this_week {
                        days[day].routine_id
                    } else {
                        match coming.iter().find(|c| c.date == next_dates[day]) {
                            Some(change) => change.routine_id,
                            None => week.as_ref().and_then(|w| w.days[day]),
                        }
                    };
                    there(planned).map(|routine_id| NextDay {
                        day: day as u8,
                        routine_id,
                        this_week,
                    })
                })
            })
            .collect();
        let missed = days
            .iter()
            .find(|d| d.missed && there(d.routine_id).is_some())
            .map(|d| d.day);
        let done = days
            .iter()
            .filter_map(|d| d.done_workout.map(|id| done_workout(&self.db, d.day, id)))
            .collect::<Result<_>>()?;
        Ok(WeekOverview {
            week,
            days,
            done,
            routines: used,
            next,
            missed,
            coming,
        })
    }

    /// A week of the saved routines, in their order, spread over it as a plan without one is.
    /// Nothing is saved.
    pub fn suggest_week(&self) -> Result<Week> {
        let ids: Vec<i64> = routines::all(&self.db)?.iter().map(|r| r.id).collect();
        ensure!(!ids.is_empty(), "Make a workout first");
        let count = ids.len().min(DAYS);
        let days = fit_plan::spread(count as i64, count)
            .into_iter()
            .map(|i| i.map(|i| ids[i as usize]))
            .collect();
        Ok(Week {
            id: 0,
            name: "My plan".into(),
            days,
            active: false,
        })
    }

    /// One calendar week, Monday first. `day_starts_ms` are the local starts of its seven days and
    /// of the Monday after, `dates` its seven days, and `today` the index of today among them.
    pub fn week_view(
        &self,
        day_starts_ms: Vec<i64>,
        dates: Vec<String>,
        today: u8,
    ) -> Result<Vec<DayPlan>> {
        self.days_of(day_starts_ms, dates, today, None)
    }

    /// [`Store::week_view`], where `now` is the real date if that is not `today`'s.
    fn days_of(
        &self,
        day_starts_ms: Vec<i64>,
        dates: Vec<String>,
        today: u8,
        now: Option<String>,
    ) -> Result<Vec<DayPlan>> {
        ensure!(
            day_starts_ms.len() == DAYS + 1 && increasing(&day_starts_ms),
            "The days of the week are not valid"
        );
        ensure!(
            dates.len() == DAYS && dates.iter().all(|d| is_date(d)) && increasing(&dates),
            "The dates of the week are not valid"
        );
        ensure!(usize::from(today) < DAYS, "Today is not in the week");
        let active: Option<(String, i64)> = self
            .db
            .query_row(
                "SELECT active_since, id FROM weeks WHERE active_since IS NOT NULL",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        let mut slot = self
            .db
            .prepare("SELECT routine_id FROM week_days WHERE week_id = ?1 AND day = ?2")?;
        let mut change = self.db.prepare(&format!(
            "SELECT routine_id, {APPS} FROM day_changes WHERE date = ?1"
        ))?;
        // A start that is still to come was saved while the phone's date was ahead: it hides
        // nothing.
        let now = now.unwrap_or_else(|| dates[usize::from(today)].clone());
        let mut days = Vec::with_capacity(DAYS);
        for (day, date) in (0u8..).zip(dates) {
            let changed: Option<(Option<i64>, bool)> = change
                .query_row([&date], |r| Ok((r.get(0)?, r.get(1)?)))
                .optional()?;
            let routine_id = match (changed, &active) {
                (Some((routine, _)), _) => routine,
                // Days before the week was taken into use were never its training days.
                (None, Some((since, week))) if date >= *since || *since > now => slot
                    .query_row(params![week, day], |r| r.get(0))
                    .optional()?,
                (None, _) => None,
            };
            let at = usize::from(day);
            let (from, to) = (day_starts_ms[at], day_starts_ms[at + 1]);
            let planned = match routine_id {
                Some(routine) => first_of(&self.db, routine, from, to)?,
                None => None,
            };
            let done_workout = match planned {
                Some(id) => Some(id),
                None => first_done(&self.db, from, to)?,
            };
            // A date changed before the week was in use is not one of its misses. Made up ones are
            // taken off below.
            let missed = day < today
                && routine_id.is_some()
                && done_workout.is_none()
                && active.as_ref().is_some_and(|(since, _)| date >= *since);
            days.push(DayPlan {
                day,
                date,
                routine_id,
                changed: changed.is_some_and(|(_, apps)| !apps),
                done_workout,
                planned_done: planned.is_some(),
                missed,
                made_up: false,
            });
        }
        take_off_made_up(&self.db, &day_starts_ms, today, &mut days)?;
        Ok(days)
    }

    /// Which part of the body is behind this week, if the week in use gives it a fair share of its
    /// sets (half of the most) and less than half as much has been done of it as of the most
    /// trained. Takes what `week_view` takes.
    pub fn low_group(
        &self,
        day_starts_ms: Vec<i64>,
        dates: Vec<String>,
        today: u8,
    ) -> Result<Option<LowGroup>> {
        let days = self.week_view(day_starts_ms.clone(), dates, today)?;
        if !all(&self.db)?.iter().any(|w| w.active) {
            return Ok(None);
        }
        let mut done: HashMap<String, i64> = HashMap::new();
        for muscle in self.muscle_sets(day_starts_ms[0], day_starts_ms[DAYS])? {
            *done.entry(muscle.group).or_default() += muscle.sets;
        }
        let most_done = done.values().copied().max().unwrap_or(0);
        let (planned, trains) = plan_of(&self.db, &days)?;
        let most_planned = planned.values().copied().max().unwrap_or(0);
        let low = planned
            .iter()
            .map(|(&group, &sets)| (done.get(group).copied().unwrap_or(0), -sets, group))
            .filter(|&(done, sets, _)| -sets * 2 >= most_planned && done * 2 < most_done)
            .min();
        let Some((_, _, group)) = low else {
            return Ok(None);
        };
        let next = days.iter().zip(trains).find(|(day, (groups, _))| {
            day.day >= today && day.done_workout.is_none() && groups.contains(&group)
        });
        let (day, routine) = match next {
            Some((day, (_, name))) => (Some(day.day), name),
            None => (None, None),
        };
        Ok(Some(LowGroup {
            group: group.to_string(),
            day,
            routine,
        }))
    }

    /// A start more than a day ahead was saved while the phone's date was wrong, and the dates the
    /// app made for it would turn up when that week comes: they go. One day ahead is only a trip
    /// west on the day the week was taken. Call it with the real date.
    pub fn forget_dates_ahead(&mut self, today: String) -> Result<()> {
        check_date(&today)?;
        let ahead: Option<String> = self
            .db
            .query_row(
                "SELECT active_since FROM weeks WHERE active_since > date(?1, '+1 day')",
                [&today],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(since) = ahead {
            let tx = self.db.savepoint()?;
            forget_app_dates(&tx, &since)?;
            tx.commit()?;
        }
        Ok(())
    }

    /// What to do on one date instead of what the week says. None is rest.
    pub fn set_date(&mut self, date: String, routine_id: Option<i64>) -> Result<()> {
        self.set_dates(vec![DateChange { date, routine_id }])
    }

    /// The same for several dates, as when a workout moves to another day: all or nothing.
    pub fn set_dates(&mut self, changes: Vec<DateChange>) -> Result<()> {
        let tx = self.db.savepoint()?;
        for change in changes {
            change_date(&tx, &change.date, change.routine_id)?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Undoes a change: back to what the week says, or to what the app had put there.
    pub fn clear_date(&mut self, date: String) -> Result<()> {
        check_date(&date)?;
        let tx = self.db.savepoint()?;
        tx.execute(
            "UPDATE day_changes SET routine_id = app_routine_id
             WHERE date = ?1 AND app_routine_id IS NOT NULL",
            [&date],
        )?;
        tx.execute(
            "DELETE FROM day_changes WHERE date = ?1 AND app_routine_id IS NULL",
            [&date],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// The week, whatever the app or anybody put on the date: a trainer's "as the week says".
    pub(crate) fn drop_date(&mut self, date: &str) -> Result<()> {
        check_date(date)?;
        self.db
            .execute("DELETE FROM day_changes WHERE date = ?1", [date])?;
        Ok(())
    }

    /// Calendar weeks in a row with a finished workout, ending this week or last week.
    /// `week_starts_ms` are the local starts of weeks, this week first; no more are counted than
    /// are given.
    pub fn weeks_in_a_row(&self, week_starts_ms: Vec<i64>) -> Result<u32> {
        ensure!(
            week_starts_ms.windows(2).all(|pair| pair[0] > pair[1]),
            "The weeks are not in order"
        );
        let mut end = i64::MAX;
        let mut count = 0;
        for (i, &start) in week_starts_ms.iter().enumerate() {
            if first_done(&self.db, start, end)?.is_some() {
                count += 1;
            } else if i > 0 {
                break;
            }
            end = start;
        }
        Ok(count)
    }
}
