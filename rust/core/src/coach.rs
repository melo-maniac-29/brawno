//! The client's side of personal training: what is sent to the trainer, and what the trainer changed,
//! written into the person's own weeks and dates.
//!
//! The app carries the text both ways; [`Store::coach_compose`] writes a request and
//! [`Store::coach_apply`] takes the request and its answer. Every call names the account it is for,
//! and does nothing for another one.
use std::collections::BTreeSet;

use anyhow::{ensure, Context};
use brawno_api::coach as api;
use rusqlite::{params, OptionalExtension};
use serde_json::value::RawValue;

use crate::{
    db::{from_json, to_json},
    plans, routines, weeks, CoachChange, CoachDay, CoachMine, Place, Plan, Result, Routine,
    Section, Store, Week,
};

/// Room left in a request of [`api::MAX_SYNC`] for everything but the workouts.
const WORKOUT_BYTES: usize = api::MAX_SYNC / 2;

/// Equal texts for equal plans, whoever wrote them.
pub(crate) fn canonical(json: &str) -> Result<String> {
    let value: serde_json::Value = serde_json::from_str(json).context("The plan is not valid")?;
    Ok(value.to_string())
}

fn short(text: &str, most: usize) -> String {
    text.chars().take(most).collect()
}

/// FNV-1a: the same on every version of the app.
fn digest(text: &str) -> i64 {
    text.bytes().fold(0xcbf2_9ce4_8422_2325_u64, |h, b| {
        (h ^ u64::from(b)).wrapping_mul(0x0000_0100_0000_01b3)
    }) as i64
}

fn raw(json: Option<&str>) -> Result<Option<Box<RawValue>>> {
    json.filter(|j| *j != "null")
        .map(|j| RawValue::from_string(j.to_string()).context("The plan is not valid"))
        .transpose()
}

/// A routine as a plan file has it: no weights.
fn bare(mut routine: Routine, notes: bool) -> Routine {
    routine.id = 0;
    for exercise in &mut routine.exercises {
        if !notes {
            exercise.notes.clear();
        }
        for set in &mut exercise.sets {
            set.target.weight_grams = None;
        }
    }
    routine
}

/// The note a plan has on an exercise in one part of one of its routines.
fn note_of<'a>(
    plan: Option<&'a fit_plan::Plan>,
    routine: &str,
    exercise: &str,
    section: Section,
) -> &'a str {
    let part = crate::plans::part_to(section);
    plan.and_then(|p| p.routines.iter().find(|r| r.name.trim() == routine))
        .and_then(|r| {
            r.exercises
                .iter()
                .find(|e| e.id == exercise && e.part == part)
        })
        .map_or("", |e| e.notes.as_str())
}

/// The person's note with the trainer's under it. `last` is what the trainer's was before, which
/// goes when theirs changes.
fn both_notes(here: &str, last: &str, new: &str) -> String {
    let own = if here == last {
        ""
    } else {
        here.strip_suffix(last)
            .filter(|_| !last.is_empty())
            .and_then(|s| s.strip_suffix('\n'))
            .unwrap_or(here)
    };
    if own.is_empty() {
        new.to_string()
    } else if new.is_empty() || own.contains(new) {
        own.to_string()
    } else {
        format!("{own}\n{new}")
    }
}

struct State {
    relation: String,
    trainer: api::Trainer,
    seq: i64,
    shift: i64,
}

impl Store {
    fn coach_state(&self, account: &str) -> Result<Option<State>> {
        let found: Option<(String, String, i64, i64)> = self
            .db
            .query_row(
                "SELECT relation, trainer, seq, shift FROM coach WHERE id = 1 AND account = ?1",
                [account],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
            )
            .optional()?;
        found
            .map(|(relation, trainer, seq, shift)| {
                Ok(State {
                    relation,
                    trainer: from_json(&trainer)?,
                    seq,
                    shift,
                })
            })
            .transpose()
    }

    /// Forgets everything about a trainer. The weeks stay: they are the person's own.
    pub fn coach_reset(&mut self) -> Result<()> {
        let tx = self.db.transaction()?;
        for table in [
            "coach",
            "coach_slots",
            "coach_sent",
            "coach_asks",
            "coach_weights",
        ] {
            tx.execute(&format!("DELETE FROM {table}"), [])?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Forgets the trainer of anyone but `account`, who is signed in now.
    pub fn coach_keep_only(&mut self, account: &str) -> Result<()> {
        let another: bool = self.db.query_row(
            "SELECT EXISTS (SELECT 1 FROM coach WHERE account <> ?1)",
            [account],
            |r| r.get(0),
        )?;
        if another {
            self.coach_reset()?;
        }
        Ok(())
    }

    /// Takes in what the service says of the person's coaching (`MyCoaching`). A new relation, or
    /// none, starts from nothing.
    pub fn coach_mine_set(&mut self, account: &str, mine: &str) -> Result<()> {
        let mine: api::MyCoaching = from_json(mine)?;
        let Some(trainer) = mine.trainer else {
            return self.coach_reset();
        };
        let found = self.coach_state(account)?;
        match found {
            Some(state) if state.relation == trainer.relation => {
                let before = state.trainer.sharing;
                if before.weight && !trainer.sharing.weight {
                    // The service has deleted them; shared again, they are sent again.
                    self.db.execute("DELETE FROM coach_weights", [])?;
                }
                if before.history && !trainer.sharing.history {
                    // The service has deleted them; shared again, they are sent again.
                    self.db.execute(
                        "DELETE FROM coach_sent WHERE ended_ms < ?1",
                        [trainer.from_ms],
                    )?;
                }
                self.db.execute(
                    "UPDATE coach SET trainer = ?1 WHERE id = 1",
                    [to_json(&trainer)?],
                )?;
            }
            _ => {
                self.coach_reset()?;
                self.db.execute(
                    "INSERT INTO coach (id, account, relation, trainer) VALUES (1, ?1, ?2, ?3)",
                    params![account, trainer.relation, to_json(&trainer)?],
                )?;
            }
        }
        Ok(())
    }

    pub fn coach_mine(&self, account: &str) -> Result<Option<CoachMine>> {
        let update = self.db.query_row(
            "SELECT EXISTS (SELECT 1 FROM coach_slots WHERE unread)",
            [],
            |r| r.get(0),
        )?;
        Ok(self.coach_state(account)?.map(|s| CoachMine {
            relation: s.relation,
            trainer_id: s.trainer.person.id,
            name: s.trainer.person.name,
            from_ms: s.trainer.from_ms,
            history: s.trainer.sharing.history,
            weight: s.trainer.sharing.weight,
            notes: s.trainer.sharing.notes,
            seq: s.seq,
            update,
        }))
    }

    /// The week in use as a plan file, or "null" for none.
    pub(crate) fn coach_week_value(&self, notes: bool) -> Result<String> {
        let Some(week) = weeks::all(&self.db)?.into_iter().find(|w| w.active) else {
            return Ok("null".into());
        };
        self.week_as_plan(&week, notes)
    }

    fn week_as_plan(&self, week: &Week, notes: bool) -> Result<String> {
        let mut list: Vec<Routine> = Vec::new();
        let mut ids = Vec::new();
        let mut days = Vec::new();
        for day in &week.days {
            let routine = match day {
                Some(id) => routines::find(&self.db, *id)?.filter(|r| !r.exercises.is_empty()),
                None => None,
            };
            days.push(match routine {
                Some(routine) => Some(match ids.iter().position(|id| *id == routine.id) {
                    Some(i) => i as u32,
                    None => {
                        ids.push(routine.id);
                        list.push(routine);
                        (list.len() - 1) as u32
                    }
                }),
                None => None,
            });
        }
        if list.is_empty() {
            return Ok("null".into());
        }
        let training = days.iter().flatten().count() as i64;
        self.coach_plan(&short(&week.name, 80), list, days, training, notes)
    }

    /// One routine as a plan file, as a changed date is sent.
    pub(crate) fn coach_routine_value(&self, routine: Routine, notes: bool) -> Result<String> {
        let name = short(&routine.name, 80);
        self.coach_plan(&name, vec![routine], Vec::new(), 1, notes)
    }

    pub(crate) fn coach_plan(
        &self,
        title: &str,
        routines: Vec<Routine>,
        week: Vec<Option<u32>>,
        days: i64,
        notes: bool,
    ) -> Result<String> {
        let plan = Plan {
            title: title.to_string(),
            about: String::new(),
            author: String::new(),
            place: Place::Gym,
            days,
            week,
            routines: routines.into_iter().map(|r| bare(r, notes)).collect(),
        };
        canonical(&self.write_plan(plan)?)
    }

    /// The changed date as it is now: none when the week says what is done.
    fn date_value(&self, date: &str, notes: bool) -> Result<Option<String>> {
        let found: Option<Option<i64>> = self
            .db
            .query_row(
                "SELECT routine_id FROM day_changes WHERE date = ?1",
                [date],
                |r| r.get(0),
            )
            .optional()?;
        let Some(routine) = found else {
            return Ok(None);
        };
        let routine = match routine {
            Some(id) => routines::find(&self.db, id)?.filter(|r| !r.exercises.is_empty()),
            None => None,
        };
        Ok(Some(match routine {
            Some(routine) => self.coach_routine_value(routine, notes)?,
            None => "null".into(),
        }))
    }

    fn random_id(&self) -> Result<String> {
        Ok(self
            .db
            .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))?)
    }

    fn pending_changes(&self, today: &str, notes: bool) -> Result<Vec<api::Change>> {
        let mut keys: BTreeSet<String> = BTreeSet::from([api::WEEK.to_string()]);
        for query in [
            "SELECT 'date:' || date FROM day_changes WHERE date >= ?1",
            "SELECT key FROM coach_slots WHERE key >= 'date:' || ?1 AND key < 'date;'",
        ] {
            let mut statement = self.db.prepare(query)?;
            let found = statement.query_map([today], |r| r.get::<_, String>(0))?;
            for key in found {
                keys.insert(key?);
            }
        }
        let mut changes = Vec::new();
        // The week first: it may drop dates.
        for key in keys.iter().rev() {
            // Not over a plan the person has not seen.
            let unread: bool = self.db.query_row(
                "SELECT EXISTS (SELECT 1 FROM coach_slots WHERE key = ?1 AND unread)",
                [key],
                |r| r.get(0),
            )?;
            if unread {
                continue;
            }
            let local = match key.strip_prefix("date:") {
                Some(date) => self.date_value(date, notes),
                None => self.coach_week_value(notes).map(Some),
            };
            // A week that no plan file can hold is not sent.
            let Ok(local) = local else { continue };
            type Kept = (i64, Option<String>, Option<String>, Option<String>);
            let found: Option<Kept> = self
                .db
                .query_row(
                    "SELECT version, agreed, change_id, change_value FROM coach_slots WHERE key = ?1",
                    [key],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                )
                .optional()?;
            let (version, agreed, id, sending) = found.unwrap_or((0, None, None, None));
            let same = local == agreed
                || (key == api::WEEK && agreed.is_none() && local.as_deref() == Some("null"));
            if same {
                continue;
            }
            // Sent again after a failure, it keeps its id.
            let id = match id.filter(|_| sending == local) {
                Some(id) => id,
                None => {
                    let id = self.random_id()?;
                    self.db.execute(
                        "INSERT INTO coach_slots (key, change_id, change_value) VALUES (?1, ?2, ?3)
                         ON CONFLICT (key) DO UPDATE SET change_id = ?2, change_value = ?3",
                        params![key, id, local],
                    )?;
                    id
                }
            };
            changes.push(api::Change {
                id,
                key: key.clone(),
                base: version,
                as_week: local.is_none(),
                value: raw(local.as_deref())?,
            });
            if changes.len() == api::MAX_CHANGES {
                break;
            }
        }
        Ok(changes)
    }

    /// A finished workout as it is shared. `date` is kept once sent, so a journey does not move it.
    fn shared_workout(
        &self,
        id: i64,
        uid: String,
        date: String,
        notes: bool,
    ) -> Result<api::Workout> {
        let workout = self.workout(id)?;
        let mut exercises: Vec<api::Exercise> = workout
            .exercises
            .iter()
            .filter_map(|e| {
                let sets: Vec<api::Set> = e
                    .sets
                    .iter()
                    .filter(|s| s.done_at_ms.is_some())
                    .map(|s| api::Set {
                        set_type: set_type_name(s.set_type).into(),
                        weight_g: s.values.weight_grams.map(|v| v.min(2_000_000)),
                        reps: s.values.reps.map(|v| v.min(10_000)),
                        seconds: s.values.duration_s.map(|v| v.min(86_400)),
                        metres: s.values.distance_m.map(|v| v.min(1_000_000)),
                    })
                    .collect();
                let part = crate::plans::part_to(e.section);
                (!sets.is_empty()).then(|| api::Exercise {
                    id: e.exercise.id.clone(),
                    name: short(&e.exercise.name, 100),
                    part,
                    sets,
                    notes: (notes && !e.notes.is_empty()).then(|| short(&e.notes, 1000)),
                })
            })
            .take(40)
            .collect();
        // Nothing of the workout part was done: the empty row finishing keeps to say so is sent,
        // which no screen shows and `workout` leaves out.
        if !exercises.iter().any(|e| e.part.is_workout()) {
            let mark = self
                .db
                .query_row(
                    "SELECT x.id, x.name FROM workout_exercises e
                     JOIN exercises x ON x.id = e.exercise_id
                     WHERE e.workout_id = ?1 AND e.section = '\"Workout\"' LIMIT 1",
                    [id],
                    |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)),
                )
                .optional()?;
            if let Some((id, name)) = mark {
                exercises.truncate(39);
                exercises.push(api::Exercise {
                    id,
                    name: short(&name, 100),
                    part: fit_plan::Part::Workout,
                    sets: Vec::new(),
                    notes: None,
                });
            }
        }
        Ok(api::Workout {
            uid,
            started_ms: workout.started_ms,
            ended_ms: workout.ended_ms.context("That workout is running")?,
            date,
            name: short(&workout.name, 100),
            exercises,
            notes: (notes && !workout.notes.is_empty()).then(|| short(&workout.notes, 1000)),
        })
    }

    /// Those not yet sent as they are now, newest first, and those sent and deleted since.
    fn pending_workouts(
        &self,
        sharing: api::Sharing,
        from_ms: i64,
        now_ms: i64,
    ) -> Result<(Vec<api::Workout>, Vec<api::Removed>)> {
        let mut statement = self.db.prepare(
            "SELECT w.id, w.uid,
                    ifnull(CASE WHEN s.started_ms = w.started_ms THEN s.date END,
                           date(w.started_ms / 1000, 'unixepoch', 'localtime')),
                    s.digest
             FROM workouts w
             LEFT JOIN coach_sent s ON s.uid = w.uid
             WHERE w.ended_ms IS NOT NULL AND w.ended_ms >= ?1
             ORDER BY w.started_ms DESC, w.id DESC",
        )?;
        let from = if sharing.history { 0 } else { from_ms };
        let rows = statement.query_map([from], |r| {
            Ok((
                r.get::<_, i64>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, Option<i64>>(3)?,
            ))
        })?;
        let mut workouts = Vec::new();
        let mut bytes = 0;
        for row in rows {
            let (id, uid, date, sent) = row?;
            let workout = self.shared_workout(id, uid, date, sharing.notes)?;
            // One the service would not take waits: it is not marked as sent.
            let sets: usize = workout.exercises.iter().map(|e| e.sets.len()).sum();
            if sets > api::MAX_SETS || workout.ended_ms > now_ms + 86_400_000 {
                continue;
            }
            let text = to_json(&workout)?;
            if sent == Some(digest(&text)) {
                continue;
            }
            bytes += text.len();
            if !workouts.is_empty() && bytes > WORKOUT_BYTES {
                break;
            }
            workouts.push(workout);
            if workouts.len() == api::MAX_WORKOUTS {
                break;
            }
        }
        let mut statement = self.db.prepare(
            // Gone, or moved to before what is shared: by its id, so that a changed start is a
            // change and not a removal.
            "SELECT uid, started_ms FROM coach_sent s WHERE NOT EXISTS
                 (SELECT 1 FROM workouts w WHERE w.uid = s.uid AND w.ended_ms >= ?2)
             LIMIT ?1",
        )?;
        let removed = statement
            .query_map([api::MAX_WORKOUTS as i64, from], |r| {
                Ok(api::Removed {
                    uid: r.get(0)?,
                    started_ms: r.get(1)?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        Ok((workouts, removed))
    }

    /// Of the latest, those from the first day of coaching, `from_ms`, that are not sent yet.
    fn weights_to_send(&self, from_ms: i64, now_ms: i64) -> Result<Vec<api::Weight>> {
        let mut statement = self
            .db
            .prepare(
            "SELECT at_ms, grams FROM (SELECT at_ms, grams FROM body_weights ORDER BY at_ms DESC LIMIT 100) w
             WHERE NOT EXISTS (SELECT 1 FROM coach_weights c WHERE c.at_ms = w.at_ms AND c.grams = w.grams)
             AND at_ms <= ?1 + 86400000 AND at_ms >= ?2",
        )?;
        let found = statement.query_map([now_ms, from_ms], |r| {
            Ok(api::Weight {
                at_ms: r.get(0)?,
                grams: r.get(1)?,
            })
        })?;
        Ok(found.collect::<rusqlite::Result<_>>()?)
    }

    /// The next request to `sync`, or nothing when the trainer has all there is. `today` is the
    /// local date, `week_of` the Monday of its week and `now_ms` the time now. With `new_week`, the
    /// service has not heard of this week, and is told even when nothing else waits.
    pub fn coach_compose(
        &mut self,
        account: &str,
        today: &str,
        week_of: &str,
        now_ms: i64,
        new_week: bool,
    ) -> Result<Option<String>> {
        ensure!(
            weeks::is_date(today) && weeks::is_date(week_of),
            "That date is not valid"
        );
        let Some(state) = self.coach_state(account)? else {
            return Ok(None);
        };
        // Not to be sent: a date the app made while the phone's date was ahead.
        self.forget_dates_ahead(today.to_string())?;
        // By the service's clock, where the phone's is wrong.
        let now_ms = now_ms.saturating_add(state.shift);
        let sharing = state.trainer.sharing;
        let changes = self.pending_changes(today, sharing.notes)?;
        let (workouts, removed) = self.pending_workouts(sharing, state.trainer.from_ms, now_ms)?;
        let weights = if sharing.weight {
            self.weights_to_send(state.trainer.from_ms, now_ms)?
        } else {
            Vec::new()
        };
        let unweighed: Vec<i64> = self
            .db
            .prepare(
                // Deleted since, or from before the first day, as apps once sent them.
                "SELECT at_ms FROM coach_weights c WHERE at_ms < ?1 OR NOT EXISTS
                     (SELECT 1 FROM body_weights w WHERE w.at_ms = c.at_ms) LIMIT 100",
            )?
            .query_map([state.trainer.from_ms], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        let mut statement = self
            .db
            .prepare("SELECT key, ask, version FROM coach_asks ORDER BY key LIMIT ?1")?;
        let asks: Vec<api::Ask> = statement
            .query_map([api::MAX_CHANGES as i64], |r| {
                Ok(api::Ask {
                    key: r.get(0)?,
                    ask: r.get(1)?,
                    version: r.get(2)?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        if !new_week
            && changes.is_empty()
            && workouts.is_empty()
            && removed.is_empty()
            && weights.is_empty()
            && unweighed.is_empty()
            && asks.is_empty()
        {
            return Ok(None);
        }
        // Later than the last, also with the clock set back: the service takes an earlier one for a
        // request that arrives late.
        let sent_ms = self.db.query_row(
            "UPDATE coach SET sent = max(?1, sent + 1) WHERE id = 1 RETURNING sent",
            [now_ms],
            |r| r.get(0),
        )?;
        Ok(Some(to_json(&api::Sync {
            v: api::VERSION,
            relation: state.relation,
            since: state.seq,
            week_of: week_of.to_string(),
            sent_ms,
            changes,
            workouts,
            removed,
            weights,
            unweighed,
            asks,
        })?))
    }

    /// Takes in the answer to `request` (none for a plain read of the training), for the account and
    /// relation it was asked for. An answer for another relation is left alone.
    pub fn coach_apply(
        &mut self,
        account: &str,
        request: Option<&str>,
        answer: &str,
        today: &str,
        now_ms: i64,
    ) -> Result<bool> {
        // All of an answer or none of it, also across a crash. What it calls takes savepoints of
        // its own inside this one.
        self.db.execute_batch("SAVEPOINT answer")?;
        let taken = self.coach_take_in(account, request, answer, today, now_ms);
        let end = if taken.is_ok() {
            "RELEASE answer"
        } else {
            "ROLLBACK TO answer; RELEASE answer"
        };
        self.db.execute_batch(end)?;
        taken
    }

    fn coach_take_in(
        &mut self,
        account: &str,
        request: Option<&str>,
        answer: &str,
        today: &str,
        now_ms: i64,
    ) -> Result<bool> {
        let training: api::Training = from_json(answer)?;
        let Some(state) = self
            .coach_state(account)?
            .filter(|s| s.relation == training.relation)
        else {
            return Ok(false);
        };
        let lost: BTreeSet<&str> = training.lost.iter().map(String::as_str).collect();
        let shift = match training.now {
            0 => state.shift,
            theirs => theirs.saturating_sub(now_ms),
        };
        // What was composed by a clock then found to be wrong goes again.
        let wrong = shift.abs_diff(state.shift) > 300_000;
        if let Some(request) = request {
            let latest = match training.now {
                0 => i64::MAX,
                theirs => theirs.saturating_add(86_400_000),
            };
            self.coach_sent_off(from_json(request)?, &lost, wrong, latest)?;
        }
        // The service takes no time past its own, so none past it is kept to stay above.
        self.db.execute(
            "UPDATE coach SET shift = ?1, sent = CASE ?2 WHEN 0 THEN sent ELSE min(sent, ?2) END
             WHERE id = 1",
            [shift, training.now],
        )?;
        let notes = state.trainer.sharing.notes;
        let mut slots: Vec<&api::Slot> = training.slots.iter().collect();
        // The week first: a new one drops the dates changed for the old.
        slots.sort_by_key(|s| s.key != api::WEEK);
        // What cannot be seen yet is in every answer until it can, or is gone at the service.
        self.db.execute("UPDATE coach_slots SET unread = 0", [])?;
        let mut changed = false;
        for slot in slots {
            changed |= self.coach_take(slot, today, notes)?;
        }
        // Held back while something cannot be seen, so that it comes again after an update.
        self.db.execute(
            "UPDATE coach SET seq = ?1 WHERE id = 1
             AND NOT EXISTS (SELECT 1 FROM coach_slots WHERE unread)",
            [training.seq],
        )?;
        Ok(changed)
    }

    /// Notes what the service has. With `again`, or for what ends after `latest`, which it left
    /// out, a workout or weight is not marked and so goes again.
    fn coach_sent_off(
        &mut self,
        mut sent: api::Sync,
        lost: &BTreeSet<&str>,
        again: bool,
        latest: i64,
    ) -> Result<()> {
        if again {
            sent.workouts.clear();
            sent.removed.clear();
            sent.weights.clear();
            sent.unweighed.clear();
        }
        sent.workouts.retain(|w| w.ended_ms <= latest);
        sent.weights.retain(|w| w.at_ms <= latest);
        for at_ms in &sent.unweighed {
            self.db
                .execute("DELETE FROM coach_weights WHERE at_ms = ?1", [at_ms])?;
        }
        for change in &sent.changes {
            if lost.contains(change.id.as_str()) {
                continue;
            }
            let value = (!change.as_week).then(|| {
                change
                    .value
                    .as_ref()
                    .map_or_else(|| "null".to_string(), |v| v.get().to_string())
            });
            self.db.execute(
                "UPDATE coach_slots SET agreed = ?2, change_id = NULL, change_value = NULL WHERE key = ?1",
                params![change.key, value],
            )?;
        }
        for workout in &sent.workouts {
            self.db.execute(
                "INSERT OR REPLACE INTO coach_sent (uid, started_ms, ended_ms, date, digest)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![
                    workout.uid,
                    workout.started_ms,
                    workout.ended_ms,
                    workout.date,
                    digest(&to_json(workout)?)
                ],
            )?;
        }
        for removed in &sent.removed {
            self.db
                .execute("DELETE FROM coach_sent WHERE uid = ?1", [&removed.uid])?;
        }
        for weight in &sent.weights {
            self.db.execute(
                "INSERT OR REPLACE INTO coach_weights (at_ms, grams) VALUES (?1, ?2)",
                [weight.at_ms, weight.grams],
            )?;
        }
        for ask in &sent.asks {
            self.db.execute(
                "DELETE FROM coach_asks WHERE key = ?1 AND ask = ?2 AND version = ?3",
                params![ask.key, ask.ask, ask.version],
            )?;
        }
        Ok(())
    }

    /// One slot of the answer. True when the person's week or a date changed with it.
    fn coach_take(&mut self, slot: &api::Slot, today: &str, notes: bool) -> Result<bool> {
        let known: Option<(i64, Option<String>)> = self
            .db
            .query_row(
                "SELECT version, server FROM coach_slots WHERE key = ?1",
                [&slot.key],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        let (version, server) = known.unwrap_or((0, None));
        if slot.version <= version {
            return Ok(false);
        }
        let date = slot.key.strip_prefix("date:");
        if date.is_some_and(|d| !weeks::is_date(d) || d < today)
            || (date.is_none() && slot.key != api::WEEK)
        {
            return Ok(false);
        }
        let value = slot
            .value
            .as_ref()
            .map(|v| canonical(v.get()))
            .transpose()?;
        let now = (!slot.as_week).then(|| value.clone().unwrap_or_else(|| "null".into()));
        let theirs = slot.author == api::Author::Trainer;
        // A new version may only say that the person has asked, or had a no.
        let apply = theirs && server != now;
        // An exercise this version lacks, or a newer format: left for later, not an end to syncing.
        let lacking = |v: &str| fit_plan::read(v, crate::plans::shipped(&self.db)).is_err();
        if apply && value.as_deref().is_some_and(lacking) {
            self.db.execute(
                "INSERT INTO coach_slots (key, unread) VALUES (?1, 1)
                 ON CONFLICT (key) DO UPDATE SET unread = 1",
                [&slot.key],
            )?;
            return Ok(false);
        }
        if apply {
            let last: Option<String> = self
                .db
                .query_row(
                    "SELECT theirs FROM coach_slots WHERE key = ?1",
                    [&slot.key],
                    |r| r.get(0),
                )
                .optional()?
                .flatten();
            let last = last.map(|t| from_json::<Theirs>(&t)).transpose()?;
            let before = last.as_ref().and_then(|t| t.value.as_deref());
            match date {
                Some(date) => {
                    self.coach_put_date(date, slot.as_week, value.as_deref(), Some(before))?
                }
                None => self.coach_put_week(value.as_deref(), today, Some(before))?,
            }
        }
        let agreed = match (apply, date) {
            (false, _) => None,
            (true, Some(date)) => Some(self.date_value(date, notes)?),
            (true, None) => Some(Some(self.coach_week_value(notes)?)),
        };
        let shown = theirs.then(|| {
            to_json(&Theirs {
                value: value.clone(),
                as_week: slot.as_week,
                was: slot.was.as_ref().map(|v| v.get().to_string()),
                was_as_week: slot.was_as_week,
                asked: slot.asked,
                at: slot.at,
            })
        });
        self.db.execute(
            "INSERT INTO coach_slots (key, version, server, theirs) VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT (key) DO UPDATE SET version = ?2, server = ?3, theirs = ?4",
            params![slot.key, slot.version, now, shown.transpose()?],
        )?;
        if let Some(agreed) = agreed {
            self.db.execute(
                "UPDATE coach_slots SET agreed = ?2, change_id = NULL, change_value = NULL,
                     seen = 0 WHERE key = ?1",
                params![slot.key, agreed],
            )?;
        }
        Ok(apply)
    }

    /// The routines of a plan file among the person's own. One that is there already stays, with
    /// the weights it has; a changed one takes over the weights of the one with its name.
    ///
    /// With `keep`, the person's own notes stay too, and it holds what the trainer's plan was
    /// before, if there was one, so that the trainer's own earlier notes are not taken for theirs.
    pub(crate) fn coach_routines(
        &mut self,
        json: &str,
        keep: Option<Option<&str>>,
    ) -> Result<(Plan, Vec<i64>)> {
        let plan = self.read_plan(json)?;
        let before: Option<fit_plan::Plan> = keep.flatten().map(from_json).transpose()?;
        let tx = self.db.savepoint()?;
        let have = routines::all(&tx)?;
        let mut ids = Vec::new();
        for mut new in plan.routines.clone() {
            // By its name, or renamed: the one with most of its exercises, if that is over half.
            let shared = |old: &&Routine| {
                new.exercises
                    .iter()
                    .filter(|e| {
                        old.exercises
                            .iter()
                            .any(|o| o.exercise_id == e.exercise_id && o.section == e.section)
                    })
                    .count()
            };
            let old = have
                .iter()
                .rev()
                .find(|r| r.name == new.name.trim())
                .or_else(|| {
                    have.iter()
                        .filter(|old| shared(old) * 2 > new.exercises.len())
                        .max_by_key(shared)
                });
            if let Some(old) = old {
                for exercise in &mut new.exercises {
                    let Some(was) = old.exercises.iter().find(|e| {
                        e.exercise_id == exercise.exercise_id && e.section == exercise.section
                    }) else {
                        continue;
                    };
                    for (i, set) in exercise.sets.iter_mut().enumerate() {
                        set.target.weight_grams = was
                            .sets
                            .get(i)
                            .or(was.sets.last())
                            .and_then(|s| s.target.weight_grams);
                    }
                    if keep.is_some() {
                        let last = note_of(
                            before.as_ref(),
                            &old.name,
                            &exercise.exercise_id,
                            exercise.section,
                        );
                        exercise.notes = both_notes(&was.notes, last, &exercise.notes);
                    }
                }
            }
            // Without notes in the plan, those here do not make it another routine.
            let notes = new.exercises.iter().any(|e| !e.notes.is_empty());
            let want = bare(new.clone(), notes);
            let same = have.iter().find(|r| {
                r.name == new.name.trim() && bare((*r).clone(), notes).exercises == want.exercises
            });
            ids.push(match same {
                Some(same) => same.id,
                None => plans::add(&tx, vec![new])?[0],
            });
        }
        tx.commit()?;
        Ok((plan, ids))
    }

    fn coach_put_date(
        &mut self,
        date: &str,
        as_week: bool,
        value: Option<&str>,
        keep: Option<Option<&str>>,
    ) -> Result<()> {
        if as_week {
            return self.drop_date(date);
        }
        let routine = match value {
            Some(value) => self.coach_routines(value, keep)?.1.first().copied(),
            None => None,
        };
        self.set_date(date.to_string(), routine)
    }

    /// A week of the same name is that week, changed. Another one is taken into use as "Use this
    /// week" does, and the old one stays.
    pub(crate) fn coach_put_week(
        &mut self,
        value: Option<&str>,
        today: &str,
        keep: Option<Option<&str>>,
    ) -> Result<()> {
        let Some(value) = value else {
            // No plan file holds a week without a workout: the person's week stays, all rest.
            let active = weeks::all(&self.db)?.into_iter().find(|w| w.active);
            if let Some(week) = active.filter(|_| keep.is_some()) {
                let days = vec![None; 7];
                self.save_week(Week { days, ..week }, today.to_string())?;
            }
            return Ok(());
        };
        let (plan, ids) = self.coach_routines(value, keep)?;
        let days: Vec<Option<i64>> = plan
            .week
            .iter()
            .map(|d| d.and_then(|i| ids.get(i as usize).copied()))
            .collect();
        let active = weeks::all(&self.db)?.into_iter().find(|w| w.active);
        match active.filter(|w| w.name == plan.title) {
            Some(week) => {
                self.save_trainers_week(Week { days, ..week }, today.to_string())?;
            }
            None => {
                let same = weeks::all(&self.db)?
                    .into_iter()
                    .find(|w| w.name == plan.title && w.days == days);
                let id = match same {
                    Some(week) => week.id,
                    None => self.save_week(
                        Week {
                            id: 0,
                            name: plan.title,
                            days,
                            active: false,
                        },
                        today.to_string(),
                    )?,
                };
                self.use_week(id, today.to_string())?;
            }
        }
        Ok(())
    }

    /// The name of the routine on each of seven days of a plan file.
    fn names(value: Option<&str>) -> Result<Vec<Option<(String, String)>>> {
        let Some(value) = value else {
            return Ok(vec![None; 7]);
        };
        let plan: fit_plan::Plan = from_json(value)?;
        plan.week_days()
            .into_iter()
            .map(|day| {
                day.and_then(|i| plan.routines.get(i as usize))
                    .map(|r| Ok((r.name.clone(), to_json(r)?)))
                    .transpose()
            })
            .collect()
    }

    fn one_name(value: Option<&str>) -> Result<Option<(String, String)>> {
        let Some(value) = value else { return Ok(None) };
        let plan: fit_plan::Plan = from_json(value)?;
        plan.routines
            .first()
            .map(|r| Ok((r.name.clone(), to_json(r)?)))
            .transpose()
    }

    /// The days of the slot `key` that differ between `was` and `value`, each a plan and whether
    /// it is only the week's own. `week` names what the week has on a day.
    pub(crate) fn changed_days(
        key: &str,
        (was, was_as_week): (Option<&str>, bool),
        (value, as_week): (Option<&str>, bool),
        week: impl Fn(u8) -> Result<Option<String>>,
    ) -> Result<Vec<CoachDay>> {
        let mut days = Vec::new();
        let Some(date) = key.strip_prefix("date:") else {
            let old = Self::names(was)?;
            let new = Self::names(value)?;
            for (day, (old, new)) in (0u8..).zip(old.into_iter().zip(new)) {
                if old != new {
                    days.push(CoachDay {
                        day,
                        date: None,
                        old: old.map(|r| r.0),
                        new: new.map(|r| r.0),
                    });
                }
            }
            return Ok(days);
        };
        let day = weekday(date);
        let side = |plan: Option<&str>, as_week: bool| -> Result<Option<String>> {
            if as_week {
                week(day)
            } else {
                Ok(Self::one_name(plan)?.map(|r| r.0))
            }
        };
        let old = side(was, was_as_week)?;
        let new = side(value, as_week)?;
        if was_as_week != as_week || was.map(canonical).transpose()?.as_deref() != value {
            days.push(CoachDay {
                day,
                date: Some(date.to_string()),
                old,
                new,
            });
        }
        Ok(days)
    }

    /// What the trainer changed and still differs from what was there, the newest first. A date
    /// that has passed is not listed.
    pub fn coach_changes(&self, account: &str, today: &str) -> Result<Vec<CoachChange>> {
        if self.coach_state(account)?.is_none() {
            return Ok(Vec::new());
        }
        let mut statement = self.db.prepare(
            "SELECT s.key, s.version, s.theirs, s.seen, a.ask FROM coach_slots s
             LEFT JOIN coach_asks a ON a.key = s.key WHERE s.theirs IS NOT NULL",
        )?;
        let rows = statement.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, i64>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, bool>(3)?,
                r.get::<_, Option<bool>>(4)?,
            ))
        })?;
        let week = weeks::all(&self.db)?.into_iter().find(|w| w.active);
        let mut found = Vec::new();
        for row in rows {
            let (key, version, theirs, seen, asking) = row?;
            let theirs: Theirs = from_json(&theirs)?;
            if key.strip_prefix("date:").is_some_and(|date| date < today) {
                continue;
            }
            // What the week says, for a side of a date that had no change of its own.
            let days = Self::changed_days(
                &key,
                (theirs.was.as_deref(), theirs.was_as_week),
                (theirs.value.as_deref(), theirs.as_week),
                |day| {
                    Ok(match week.as_ref().and_then(|w| w.days[usize::from(day)]) {
                        Some(id) => routines::find(&self.db, id)?.map(|r| r.name),
                        None => None,
                    })
                },
            )?;
            if !days.is_empty() {
                found.push(CoachChange {
                    key,
                    version,
                    at_ms: theirs.at,
                    asked: asking.unwrap_or(theirs.asked),
                    seen,
                    days,
                });
            }
        }
        found.sort_by_key(|c| std::cmp::Reverse(c.version));
        Ok(found)
    }

    pub fn coach_seen(&mut self, key: &str, version: i64) -> Result<()> {
        self.db.execute(
            "UPDATE coach_slots SET seen = 1 WHERE key = ?1 AND version = ?2",
            params![key, version],
        )?;
        Ok(())
    }

    /// Asks for what was there before, or takes the asking back. It goes with the next sync.
    /// False, and nothing is asked, where the change asked about is no longer the latest.
    pub fn coach_ask(&mut self, key: &str, ask: bool, version: i64) -> Result<bool> {
        let latest: bool = self.db.query_row(
            "SELECT EXISTS (SELECT 1 FROM coach_slots WHERE key = ?1 AND version = ?2)",
            params![key, version],
            |r| r.get(0),
        )?;
        if !latest {
            return Ok(false);
        }
        self.db.execute(
            "INSERT OR REPLACE INTO coach_asks (key, ask, version) VALUES (?1, ?2, ?3)",
            params![key, ask, version],
        )?;
        Ok(true)
    }
}

/// A trainer's slot as it is kept.
#[derive(serde::Serialize, serde::Deserialize)]
struct Theirs {
    value: Option<String>,
    as_week: bool,
    was: Option<String>,
    was_as_week: bool,
    asked: bool,
    at: i64,
}

/// 0 is Monday. `date` has been checked.
pub(crate) fn weekday(date: &str) -> u8 {
    let number = |range: std::ops::Range<usize>| date[range].parse::<i64>().unwrap_or_default();
    let (mut y, m, d) = (number(0..4), number(5..7), number(8..10));
    // Sakamoto's method, Sunday being 0.
    let offset = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4][(m - 1).clamp(0, 11) as usize];
    if m < 3 {
        y -= 1;
    }
    ((y + y / 4 - y / 100 + y / 400 + offset + d + 6) % 7) as u8
}

pub(crate) fn set_type_name(set: crate::SetType) -> &'static str {
    match set {
        crate::SetType::Normal => "normal",
        crate::SetType::WarmUp => "warm-up",
        crate::SetType::Drop => "drop",
        crate::SetType::Failure => "failure",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_weekday_is_known_from_its_date() {
        assert_eq!(weekday("2026-12-28"), 0);
        assert_eq!(weekday("2026-12-31"), 3);
        assert_eq!(weekday("2027-01-01"), 4);
        assert_eq!(weekday("2028-02-29"), 1);
    }
}
