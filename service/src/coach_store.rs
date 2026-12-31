//! What one client shares with their trainer: a Durable Object for each client. The Worker has
//! checked who is asking before anything reaches it.
//!
//! All it does between reading a request and answering is synchronous, so nothing comes in between.
use std::{
    cell::Cell,
    collections::{HashMap, HashSet},
    time::Duration,
};

use brawno_api::{
    coach::{
        Ask, Author, Change, Entry, Log, Logged, PlanChanges, Slot, Sync, Training, Weight,
        Workout, MAX_SETS, MAX_VALUE, MAX_WORKOUTS, VERSION, WEEK,
    },
    Code,
};
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use serde_json::value::RawValue;
use worker::{
    durable_object, js_sys, wasm_bindgen, Date, DurableObject, Env, Request, Response, Result,
    SqlStorageValue as Value, State,
};

use crate::{
    catalog, check,
    coach::{Head, Listed, MOST_EXACT},
    notes::{self, Theirs},
    reply::{Answer, Fail},
};

const DAY_MS: i64 = 86_400_000;
/// Dates that may be changed: from yesterday, for phones behind this clock, to 90 days ahead.
const AHEAD: i64 = 90;
/// Changes remembered: the short history, and how a change sent again is known.
const LOG: i64 = 100;
/// Body weights kept.
const WEIGHTS: i64 = 500;
/// The most one client's store may take: decades of training.
const MOST_BYTES: usize = 40 * 1024 * 1024;
/// How long an ended relation is remembered, so that a write that was waiting does not fill the
/// store again.
const FORGET_MS: u64 = 3_600_000;

const TABLES: [&str; 8] = [
    // forgot: the newest entry of the log that is no longer kept. had: the client's phone says it has
    // everything up to here.
    "CREATE TABLE IF NOT EXISTS meta (id INTEGER PRIMARY KEY, n INTEGER NOT NULL, rev INTEGER NOT NULL,
       ended INTEGER NOT NULL, week_of TEXT, forgot INTEGER NOT NULL DEFAULT 0, had INTEGER NOT NULL DEFAULT 0)",
    // value: NULL is as the week says, 'null' is rest or no week.
    "CREATE TABLE IF NOT EXISTS slots (key TEXT PRIMARY KEY, n INTEGER NOT NULL, trainer INTEGER NOT NULL,
       at INTEGER NOT NULL, value TEXT, was TEXT, asked INTEGER NOT NULL) WITHOUT ROWID",
    "CREATE TABLE IF NOT EXISTS log (n INTEGER PRIMARY KEY, id TEXT NOT NULL, key TEXT NOT NULL,
       trainer INTEGER NOT NULL, at INTEGER NOT NULL)",
    // By its id alone: its start can be changed. body: NULL once no longer there. gone: the client
    // removed it. at: how new what wrote it is, so that a late request changes nothing newer.
    "CREATE TABLE IF NOT EXISTS workouts (uid TEXT PRIMARY KEY, started_ms INTEGER NOT NULL, n INTEGER NOT NULL,
       ended_ms INTEGER NOT NULL, date TEXT NOT NULL, body TEXT, notes TEXT,
       gone INTEGER NOT NULL DEFAULT 0, at INTEGER NOT NULL) WITHOUT ROWID",
    "CREATE TABLE IF NOT EXISTS weights (at_ms INTEGER PRIMARY KEY, grams INTEGER NOT NULL)",
    // Marks of the lines of notes, so that the client's can be told from the trainer's (notes.rs):
    // theirs are the client's, with their number of words; ours the trainer's.
    "CREATE TABLE IF NOT EXISTS theirs (hash INTEGER PRIMARY KEY, words INTEGER NOT NULL)",
    "CREATE TABLE IF NOT EXISTS ours (hash INTEGER PRIMARY KEY)",
    // When the plan of each day of the week, Monday being 0, last changed. A slot's `was` cannot say
    // it: a later change of the week replaces it.
    "CREATE TABLE IF NOT EXISTS changed (day INTEGER PRIMARY KEY, at INTEGER NOT NULL)",
];
const INDEX: &str = "CREATE INDEX IF NOT EXISTS workouts_n ON workouts (n)";

#[derive(Deserialize)]
struct Meta {
    n: i64,
    rev: i64,
    ended: i64,
    week_of: Option<String>,
    forgot: i64,
    had: i64,
}

#[derive(Clone, Deserialize)]
struct SlotRow {
    key: String,
    n: i64,
    trainer: i64,
    at: i64,
    value: Option<String>,
    was: Option<String>,
    asked: i64,
}

#[derive(Deserialize)]
struct LogRow {
    n: i64,
    key: String,
    trainer: i64,
    at: i64,
}

#[derive(Deserialize)]
struct WorkoutRow {
    n: i64,
    uid: String,
    body: Option<String>,
    notes: Option<String>,
}

#[derive(Deserialize)]
struct Number {
    v: Option<i64>,
}

/// Whose lines are whose, while a request's changes are written.
struct Marks {
    theirs: Theirs,
    ours: HashSet<i64>,
    /// Lines the request may still keep.
    room: usize,
}

/// The notes of a workout, kept apart so that they can be deleted alone.
#[derive(Serialize, Deserialize)]
struct Notes {
    workout: Option<String>,
    exercises: Vec<Option<String>>,
}

fn now() -> i64 {
    Date::now().as_millis() as i64
}

fn bad(what: &str) -> Fail {
    Fail::saying(Code::BadRequest, format!("The {what} is not valid"))
}

fn text(value: impl Into<String>) -> Value {
    Value::String(value.into())
}

fn optional(value: &Option<String>) -> Value {
    value.clone().map_or(Value::Null, Value::String)
}

fn int(value: i64) -> Value {
    Value::Integer(value)
}

fn author(trainer: i64) -> Author {
    if trainer != 0 {
        Author::Trainer
    } else {
        Author::Client
    }
}

/// A stored value as it is sent: rest, no week and "as the week says" are all null there.
fn raw(value: &Option<String>) -> Answer<Option<Box<RawValue>>> {
    match value.as_deref() {
        None | Some("null") => Ok(None),
        Some(json) => Ok(Some(
            RawValue::from_string(json.to_string()).map_err(Fail::internal)?,
        )),
    }
}

/// Refuses a request with any list too long, before anything of it is written.
fn within(lists: &[(usize, usize)]) -> Answer<()> {
    if lists.iter().any(|(length, most)| length > most) {
        return Err(bad("length of a list"));
    }
    Ok(())
}

/// The plan of a change, checked. A date takes one routine.
fn plan(value: &RawValue, date: bool) -> Answer<fit_plan::Plan> {
    if value.get().len() > MAX_VALUE {
        return Err(Fail::new(Code::TooLarge));
    }
    let plan = fit_plan::read(value.get(), catalog::is_timed).map_err(|e| {
        let said: String = format!("{e:#}").chars().take(300).collect();
        Fail::saying(Code::BadPlan, said)
    })?;
    if date && plan.routines.len() != 1 {
        return Err(Fail::saying(Code::BadPlan, "A date takes one workout"));
    }
    Ok(plan)
}

/// Which exercise of a plan a note is on: the routine, the exercise and the part of the session.
type Place = (String, String, fit_plan::Part);

/// The notes of a stored plan without the client's words: what the trainer wrote.
fn trainers(value: &Option<String>, theirs: &Theirs) -> Answer<HashMap<Place, String>> {
    let Some(plan) = read(value)? else {
        return Ok(HashMap::new());
    };
    let mut notes = HashMap::new();
    for routine in plan.routines {
        for exercise in routine.exercises {
            let own = theirs.without(&exercise.notes);
            if !own.is_empty() {
                notes.insert((routine.name.clone(), exercise.id, exercise.part), own);
            }
        }
    }
    Ok(notes)
}

/// A stored value as a plan. None for rest, no week and "as the week says".
fn read(value: &Option<String>) -> Answer<Option<fit_plan::Plan>> {
    match value.as_deref() {
        None | Some("null") => Ok(None),
        Some(json) => serde_json::from_str(json).map(Some).map_err(Fail::internal),
    }
}

/// A stored value without the client's words. The trainer's stay.
fn stripped(value: &Option<String>, theirs: &Theirs) -> Answer<Option<String>> {
    let Some(mut plan) = read(value)? else {
        return Ok(value.clone());
    };
    for exercise in plan.routines.iter_mut().flat_map(|r| &mut r.exercises) {
        exercise.notes = theirs.without(&exercise.notes);
    }
    Ok(Some(serde_json::to_string(&plan).map_err(Fail::internal)?))
}

/// The routine on each of the seven days of a week that is kept, without its notes: showing or hiding
/// those changes no day.
fn days(value: &Option<String>) -> Answer<[Option<String>; 7]> {
    let mut found: [Option<String>; 7] = Default::default();
    let Some(json) = value.as_deref().filter(|v| *v != "null") else {
        return Ok(found);
    };
    let plan: fit_plan::Plan = serde_json::from_str(json).map_err(Fail::internal)?;
    for (day, at) in plan.week_days().into_iter().enumerate().take(7) {
        found[day] = at
            .and_then(|i| plan.routines.get(i as usize))
            .map(|routine| {
                let mut routine = routine.clone();
                for exercise in &mut routine.exercises {
                    exercise.notes.clear();
                }
                serde_json::to_string(&routine)
            })
            .transpose()
            .map_err(Fail::internal)?;
    }
    Ok(found)
}

/// Whether it does the day, by the app's own rule: a set of its workout part was done, or it has no
/// such part, as stretches alone. A warm-up alone does not.
fn trained(workout: &Workout) -> bool {
    let mut work = workout.exercises.iter().filter(|e| e.part.is_workout());
    match work.next() {
        None => true,
        Some(first) => !first.sets.is_empty() || work.any(|e| !e.sets.is_empty()),
    }
}

/// Refuses a workout that is not well formed. False for one to leave out while the rest is taken:
/// a real phone can have it, ahead by its clock or with more sets than are kept.
fn possible(workout: &Workout) -> Answer<bool> {
    let within = |v: Option<i64>, most: i64| v.is_none_or(|v| (0..=most).contains(&v));
    let short =
        |v: &Option<String>, most: usize| v.as_ref().is_none_or(|v| v.chars().count() <= most);
    let day = check::date(&workout.date);
    let sets: usize = workout.exercises.iter().map(|e| e.sets.len()).sum();
    let ok = check::id(&workout.uid)
        && workout.started_ms > 0
        && workout.ended_ms >= workout.started_ms
        && day.is_some_and(|d| (d - workout.started_ms / DAY_MS).abs() <= 1)
        && workout.name.chars().count() <= 100
        && short(&workout.notes, 1000)
        && workout.exercises.len() <= 40
        && workout.exercises.iter().all(|e| {
            (1..=80).contains(&e.id.len())
                && e.name.chars().count() <= 100
                && short(&e.notes, 1000)
                && e.sets.iter().all(|s| {
                    matches!(
                        s.set_type.as_str(),
                        "normal" | "warm-up" | "drop" | "failure"
                    ) && within(s.weight_g, 2_000_000)
                        && within(s.reps, 10_000)
                        && within(s.seconds, 86_400)
                        && within(s.metres, 1_000_000)
                })
        });
    if ok {
        Ok(workout.ended_ms <= now() + DAY_MS && sets <= MAX_SETS)
    } else {
        Err(bad("workout"))
    }
}

/// The body and the notes of a workout as they are kept.
fn kept(mut workout: Workout, with_notes: bool) -> Answer<(String, Option<String>)> {
    let notes = Notes {
        workout: workout.notes.take(),
        exercises: workout
            .exercises
            .iter_mut()
            .map(|e| e.notes.take())
            .collect(),
    };
    let any = notes.workout.is_some() || notes.exercises.iter().any(Option::is_some);
    let notes = (any && with_notes)
        .then(|| serde_json::to_string(&notes))
        .transpose()
        .map_err(Fail::internal)?;
    let body = serde_json::to_string(&workout).map_err(Fail::internal)?;
    Ok((body, notes))
}

/// The database of one object, counting what it reads and writes.
struct Db<'a> {
    state: &'a State,
    read: &'a Cell<usize>,
    written: &'a Cell<usize>,
}

impl Db<'_> {
    fn all<T: DeserializeOwned>(&self, query: &str, values: Vec<Value>) -> Answer<Vec<T>> {
        let cursor = self.state.storage().sql().exec(query, values)?;
        let rows = cursor.to_array()?;
        self.read.set(self.read.get() + cursor.rows_read());
        self.written.set(self.written.get() + cursor.rows_written());
        Ok(rows)
    }

    fn run(&self, query: &str, values: Vec<Value>) -> Answer<()> {
        self.all::<serde::de::IgnoredAny>(query, values).map(|_| ())
    }

    fn number(&self, query: &str, values: Vec<Value>) -> Answer<i64> {
        let row: Vec<Number> = self.all(query, values)?;
        Ok(row.first().and_then(|r| r.v).unwrap_or_default())
    }

    fn setup(&self) -> Answer<()> {
        for table in TABLES {
            self.run(table, vec![])?;
        }
        self.run(INDEX, vec![])
    }

    fn meta(&self) -> Answer<Option<Meta>> {
        let query = "SELECT n, rev, ended, week_of, forgot, had FROM meta WHERE id = 1";
        Ok(self.all(query, vec![])?.pop())
    }

    fn keep_meta(&self, n: i64, rev: i64, ended: i64) -> Answer<()> {
        let query = "INSERT INTO meta (id, n, rev, ended) VALUES (1, ?, ?, ?)
                     ON CONFLICT (id) DO UPDATE SET n = excluded.n, rev = excluded.rev, ended = excluded.ended";
        self.run(query, vec![int(n), int(rev), int(ended)])
    }

    fn wipe(&self) -> Answer<()> {
        for table in [
            "meta", "slots", "log", "workouts", "weights", "theirs", "ours", "changed",
        ] {
            self.run(&format!("DELETE FROM {table}"), vec![])?;
        }
        Ok(())
    }

    fn slot(&self, key: &str) -> Answer<Option<SlotRow>> {
        let query = "SELECT key, n, trainer, at, value, was, asked FROM slots WHERE key = ?";
        Ok(self.all(query, vec![text(key)])?.pop())
    }

    fn keep_slot(&self, slot: &SlotRow) -> Answer<()> {
        let query = "INSERT INTO slots (key, n, trainer, at, value, was, asked) VALUES (?, ?, ?, ?, ?, ?, ?)
                     ON CONFLICT (key) DO UPDATE SET n = excluded.n, trainer = excluded.trainer,
                     at = excluded.at, value = excluded.value, was = excluded.was, asked = excluded.asked";
        self.run(
            query,
            vec![
                text(&slot.key),
                int(slot.n),
                int(slot.trainer),
                int(slot.at),
                optional(&slot.value),
                optional(&slot.was),
                int(slot.asked),
            ],
        )
    }

    fn seq(&self) -> Answer<i64> {
        self.number("SELECT max(n) AS v FROM log", vec![])
    }

    fn theirs(&self) -> Answer<Theirs> {
        #[derive(Deserialize)]
        struct Marked {
            hash: i64,
            words: i64,
        }
        let mut theirs = Theirs::default();
        for row in self.all::<Marked>("SELECT hash, words FROM theirs", vec![])? {
            theirs.add(row.hash, usize::try_from(row.words).unwrap_or_default());
        }
        Ok(theirs)
    }

    fn ours(&self) -> Answer<HashSet<i64>> {
        let rows: Vec<Number> = self.all("SELECT hash AS v FROM ours", vec![])?;
        Ok(rows.into_iter().filter_map(|r| r.v).collect())
    }

    /// A note as it is kept: each of its lines marked as the writer's. A line beyond what one
    /// request or one client may mark is left out, and so is the client's where notes are off.
    fn marked(&self, note: &str, head: &Head, marks: &mut Marks) -> Answer<String> {
        let mut kept = Vec::new();
        for line in note.lines() {
            let Some((hash, words)) = notes::mark(line) else {
                continue;
            };
            if marks.room == 0 {
                break;
            }
            marks.room -= 1;
            // The client's words in a trainer's line.
            let own = if head.trainer {
                marks.theirs.without(line)
            } else {
                line.to_string()
            };
            if head.trainer && !own.is_empty() && !marks.ours.contains(&hash) {
                if marks.ours.len() >= notes::PER_CLIENT {
                    continue;
                }
                marks.ours.insert(hash);
                self.run("INSERT INTO ours (hash) VALUES (?)", vec![int(hash)])?;
            }
            // A trainer's line sent back by the client's phone stays the trainer's.
            let new =
                !head.trainer && !marks.ours.contains(&hash) && !marks.theirs.marks.contains(&hash);
            if new {
                if marks.theirs.marks.len() >= notes::PER_CLIENT {
                    continue;
                }
                marks.theirs.add(hash, words);
                let query = "INSERT INTO theirs (hash, words) VALUES (?, ?)";
                self.run(query, vec![int(hash), int(words as i64)])?;
            }
            kept.push(if head.notes { line.to_string() } else { own });
        }
        kept.retain(|line| !line.is_empty());
        Ok(kept.join("\n"))
    }

    /// Adds to the history and gives the change's number, which is its slot's version. An entry with
    /// no id takes the place of the last such one of the slot, so that asking again and again does
    /// not push changes out.
    fn note(&self, id: &str, key: &str, trainer: bool) -> Answer<i64> {
        let n = self.seq()? + 1;
        if id.is_empty() {
            self.run("DELETE FROM log WHERE id = '' AND key = ?", vec![text(key)])?;
        }
        let query = "INSERT INTO log (n, id, key, trainer, at) VALUES (?, ?, ?, ?, ?)";
        self.run(
            query,
            vec![int(n), text(id), text(key), int(trainer.into()), int(now())],
        )?;
        let oldest = "SELECT n AS v FROM log ORDER BY n DESC LIMIT 1 OFFSET ?";
        let cut = self.number(oldest, vec![int(LOG)])?;
        if cut != 0 {
            self.run("DELETE FROM log WHERE n <= ?", vec![int(cut)])?;
            self.run("UPDATE meta SET forgot = ? WHERE id = 1", vec![int(cut)])?;
        }
        Ok(n)
    }

    fn workout_n(&self) -> Answer<i64> {
        self.number("SELECT max(n) AS v FROM workouts", vec![])
    }

    /// Writes changes of the plan. Gives the ids of those of the client that the trainer's had
    /// overtaken.
    fn change(&self, changes: Vec<Change>, head: &Head) -> Answer<Vec<String>> {
        let today = now() / DAY_MS;
        // All are checked before the first is written.
        let mut lost = Vec::new();
        let mut checked = Vec::new();
        for change in changes {
            let day = change.key.strip_prefix("date:").and_then(check::date);
            let week = change.key == WEEK && !change.as_week;
            if !(week || day.is_some()) || !check::write_id(&change.id) {
                return Err(bad("change"));
            }
            let value = match (&change.value, change.as_week) {
                (_, true) | (None, _) => None,
                (Some(value), false) => Some(plan(value, day.is_some())?),
            };
            // A date that has passed, or too far off, is left alone.
            if day.is_some_and(|d| !(today - 1..=today + AHEAD).contains(&d)) {
                lost.push(change.id);
                continue;
            }
            checked.push((change.id, change.key, change.base, change.as_week, value));
        }
        let (forgot, had) = self.meta()?.map_or((0, 0), |m| (m.forgot, m.had));
        let mut marks = Marks {
            theirs: self.theirs()?,
            ours: self.ours()?,
            room: notes::PER_REQUEST,
        };
        for (id, key, base, as_week, mut plan) in checked {
            let known = "SELECT count(*) AS v FROM log WHERE id = ?";
            if self.number(known, vec![text(&id)])? != 0 {
                continue;
            }
            let found = self.slot(&key)?;
            if let Some(plan) = &mut plan {
                // What the client has not shared is left out. What the trainer wrote stays, also
                // through a change of the client's that could not send it back.
                let before = match &found {
                    Some(slot) if !head.trainer && !head.notes => {
                        trainers(&slot.value, &marks.theirs)?
                    }
                    _ => HashMap::new(),
                };
                for routine in &mut plan.routines {
                    for exercise in &mut routine.exercises {
                        exercise.notes = if !head.trainer && !head.notes {
                            let place = (routine.name.clone(), exercise.id.clone(), exercise.part);
                            before.get(&place).cloned().unwrap_or_default()
                        } else {
                            self.marked(&exercise.notes, head, &mut marks)?
                        };
                    }
                }
            }
            let value = match plan {
                _ if as_week => None,
                None => Some("null".to_string()),
                Some(plan) => Some(serde_json::to_string(&plan).map_err(Fail::internal)?),
            };
            let mut was = None;
            if let Some(slot) = &found {
                if slot.value == value {
                    // The trainer answering an ask with what is there says no.
                    if head.trainer && slot.asked != 0 {
                        let mut slot = slot.clone();
                        slot.n = self.note(&id, &key, true)?;
                        slot.asked = 0;
                        self.keep_slot(&slot)?;
                    }
                    continue;
                }
                // Sent again so late that the first time has been forgotten, or a trainer's over
                // the client's: what is there is newer than what the writer saw.
                let forgotten = slot.n > base && base < forgot;
                if forgotten || (!head.trainer && slot.trainer != 0 && base < slot.n) {
                    lost.push(id);
                    continue;
                }
                // What the client's phone has, not a step of the trainer's that never reached it.
                was = if slot.trainer != 0 && slot.n > had {
                    slot.was.clone()
                } else {
                    slot.value.clone()
                };
            }
            if key == WEEK {
                let before = found.and_then(|s| s.value);
                for (day, (was, is)) in (0..).zip(days(&before)?.iter().zip(&days(&value)?)) {
                    if was != is {
                        let query = "INSERT OR REPLACE INTO changed (day, at) VALUES (?, ?)";
                        self.run(query, vec![int(day), int(now())])?;
                    }
                }
            }
            let slot = SlotRow {
                n: self.note(&id, &key, head.trainer)?,
                trainer: head.trainer.into(),
                at: now(),
                value,
                was,
                asked: 0,
                key,
            };
            self.keep_slot(&slot)?;
        }
        Ok(lost)
    }

    fn client_has(&self, since: i64) -> Answer<()> {
        let since = since.min(self.seq()?);
        let query = "UPDATE meta SET had = ? WHERE id = 1 AND had < ?";
        self.run(query, vec![int(since), int(since)])
    }

    fn ask(&self, asks: Vec<Ask>) -> Answer<()> {
        for ask in asks {
            let Some(mut slot) = self.slot(&ask.key)? else {
                continue;
            };
            // One about an earlier state of the slot is about something else.
            if slot.trainer == 0 || ask.version < slot.n || (slot.asked != 0) == ask.ask {
                continue;
            }
            slot.n = self.note("", &ask.key, false)?;
            slot.asked = ask.ask.into();
            self.keep_slot(&slot)?;
        }
        Ok(())
    }

    /// Forgets the changed dates of more than a week ago.
    fn prune(&self) -> Answer<()> {
        let week_ago = now() - 7 * DAY_MS;
        let date = js_sys::Date::new(&wasm_bindgen::JsValue::from_f64(week_ago as f64));
        let first: String = date.to_iso_string().into();
        let query = "DELETE FROM slots WHERE key >= 'date:' AND key < ?";
        self.run(query, vec![text(format!("date:{}", &first[..10]))])
    }

    fn workouts(&self, sync: Vec<Workout>, at: i64, head: &Head) -> Answer<()> {
        let mut checked = Vec::new();
        for workout in sync {
            // Before the first day only when asked for.
            if possible(&workout)? && (head.history || workout.ended_ms >= head.from_ms) {
                checked.push((
                    workout.started_ms,
                    workout.uid.clone(),
                    workout.ended_ms,
                    workout.date.clone(),
                    kept(workout, head.notes)?,
                ));
            }
        }
        if checked.is_empty() {
            return Ok(());
        }
        if self.state.storage().sql().database_size() > MOST_BYTES {
            return Err(Fail::new(Code::TooMany));
        }
        let mut n = self.workout_n()?;
        for (started_ms, uid, ended_ms, date, (body, notes)) in checked {
            #[derive(Deserialize)]
            struct There {
                body: Option<String>,
                notes: Option<String>,
                gone: i64,
                at: i64,
            }
            let query = "SELECT body, notes, gone, at FROM workouts WHERE uid = ?";
            let there: Option<There> = self.all(query, vec![text(&uid)])?.pop();
            if let Some(t) = there {
                // Older than what is there.
                if at < t.at {
                    continue;
                }
                // Nothing new, but newer: what was composed in between stays older.
                if t.gone == 0 && t.body.as_deref() == Some(&body) && t.notes == notes {
                    let query = "UPDATE workouts SET at = ? WHERE uid = ? AND at < ?";
                    self.run(query, vec![int(at), text(uid), int(at)])?;
                    continue;
                }
            }
            n += 1;
            let query = "INSERT INTO workouts (started_ms, uid, n, ended_ms, date, body, notes, at)
                         VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (uid) DO UPDATE SET
                         started_ms = excluded.started_ms, n = excluded.n, ended_ms = excluded.ended_ms,
                         date = excluded.date, body = excluded.body, notes = excluded.notes, gone = 0,
                         at = excluded.at";
            self.run(
                query,
                vec![
                    int(started_ms),
                    text(uid),
                    int(n),
                    int(ended_ms),
                    text(date),
                    text(body),
                    optional(&notes),
                    int(at),
                ],
            )?;
        }
        Ok(())
    }

    fn remove(&self, uid: &str, n: i64) -> Answer<()> {
        let query = "UPDATE workouts SET body = NULL, notes = NULL, n = ?
                     WHERE uid = ? AND body IS NOT NULL";
        self.run(query, vec![int(n), text(uid)])
    }

    /// The client's own removal, noted also when the workout has not arrived, so that a sync which
    /// comes late does not bring it.
    fn removed(&self, started_ms: i64, uid: &str, n: i64, at: i64) -> Answer<()> {
        let query = "INSERT INTO workouts (started_ms, uid, n, ended_ms, date, gone, at)
                     VALUES (?1, ?2, ?3, ?1, '', 1, ?4) ON CONFLICT (uid) DO UPDATE SET n = excluded.n,
                     body = NULL, notes = NULL, gone = 1, at = excluded.at WHERE at < excluded.at";
        self.run(query, vec![int(started_ms), text(uid), int(n), int(at)])
    }

    fn weights(&self, weights: Vec<Weight>, head: &Head) -> Answer<()> {
        let latest = now() + DAY_MS;
        let ok = |w: &Weight| w.at_ms >= 1 && (1..=1_000_000).contains(&w.grams);
        if !weights.iter().all(ok) {
            return Err(bad("body weight"));
        }
        if !head.weight || weights.is_empty() {
            return Ok(());
        }
        // One of a day to come is left out: the phone's clock is ahead, and it sends it again.
        for weight in weights
            .into_iter()
            .filter(|w| (head.from_ms..=latest).contains(&w.at_ms))
        {
            let query = "INSERT INTO weights (at_ms, grams) VALUES (?, ?)
                         ON CONFLICT (at_ms) DO UPDATE SET grams = excluded.grams WHERE grams <> excluded.grams";
            self.run(query, vec![int(weight.at_ms), int(weight.grams)])?;
        }
        let query = "DELETE FROM weights WHERE at_ms <
                     (SELECT at_ms FROM weights ORDER BY at_ms DESC LIMIT 1 OFFSET ?)";
        self.run(query, vec![int(WEIGHTS - 1)])
    }

    /// Deletes what is no longer shared. What the trainer's phone has of it is told to go by giving
    /// each row a new number.
    fn purge(&self, head: &Head) -> Answer<()> {
        if !head.weight {
            self.run("DELETE FROM weights", vec![])?;
        }
        let mut n = self.workout_n()?;
        #[derive(Deserialize)]
        struct Key {
            uid: String,
        }
        if !head.history {
            let query = "SELECT uid FROM workouts WHERE ended_ms < ? AND body IS NOT NULL";
            for key in self.all::<Key>(query, vec![int(head.from_ms)])? {
                n += 1;
                self.remove(&key.uid, n)?;
            }
        }
        if !head.notes {
            let query = "SELECT uid FROM workouts WHERE notes IS NOT NULL";
            for key in self.all::<Key>(query, vec![])? {
                n += 1;
                let query = "UPDATE workouts SET notes = NULL, n = ? WHERE uid = ?";
                self.run(query, vec![int(n), text(key.uid)])?;
            }
            let theirs = self.theirs()?;
            let query = "SELECT key, n, trainer, at, value, was, asked FROM slots";
            for mut slot in self.all::<SlotRow>(query, vec![])? {
                let value = stripped(&slot.value, &theirs)?;
                let was = stripped(&slot.was, &theirs)?;
                if value != slot.value || was != slot.was {
                    (slot.value, slot.was) = (value, was);
                    slot.n = self.note("", &slot.key, slot.trainer != 0)?;
                    self.keep_slot(&slot)?;
                }
            }
        }
        Ok(())
    }

    fn training(&self, since: i64, lost: Vec<String>, head: &Head) -> Answer<Training> {
        let since = since.clamp(0, MOST_EXACT);
        let query =
            "SELECT key, n, trainer, at, value, was, asked FROM slots WHERE n > ? ORDER BY key";
        let mut slots = Vec::new();
        for row in self.all::<SlotRow>(query, vec![int(since)])? {
            slots.push(Slot {
                version: row.n,
                author: author(row.trainer),
                at: row.at,
                value: raw(&row.value)?,
                as_week: row.value.is_none(),
                // Of the client's own change it only tells the list which days it changed.
                was: raw(&row.was.clone().filter(|_| row.trainer != 0))?,
                was_as_week: row.trainer != 0 && row.was.is_none(),
                asked: row.asked != 0,
                key: row.key,
            });
        }
        let query = "SELECT n, key, trainer, at FROM log WHERE n > ? ORDER BY n";
        let log = self.all::<LogRow>(query, vec![int(since)])?;
        // What an older app or service left from before the first day goes, not only from sight.
        self.run(
            "DELETE FROM weights WHERE at_ms < ?",
            vec![int(head.from_ms)],
        )?;
        let weights = if head.weight {
            let query =
                "SELECT at_ms, grams FROM weights WHERE at_ms >= ? ORDER BY at_ms DESC LIMIT 100";
            self.all(query, vec![int(head.from_ms)])?
        } else {
            Vec::new()
        };
        Ok(Training {
            relation: head.n.to_string(),
            seq: self.seq()?,
            slots,
            log: log
                .into_iter()
                .map(|row| Entry {
                    version: row.n,
                    author: author(row.trainer),
                    at: row.at,
                    key: row.key,
                })
                .collect(),
            lost,
            weights,
            now: now(),
        })
    }

    fn log(&self, after: i64, head: &Head) -> Answer<Log> {
        let after = after.clamp(0, MOST_EXACT);
        let query = "SELECT n, uid, body, notes FROM workouts WHERE n > ? ORDER BY n LIMIT ?";
        let mut rows =
            self.all::<WorkoutRow>(query, vec![int(after), int(MAX_WORKOUTS as i64 + 1)])?;
        let more = rows.len() > MAX_WORKOUTS;
        rows.truncate(MAX_WORKOUTS);
        let after = rows.last().map_or(after, |r| r.n);
        let mut items = Vec::new();
        for row in rows {
            let mut workout: Option<Workout> = row
                .body
                .as_deref()
                .map(serde_json::from_str)
                .transpose()
                .map_err(Fail::internal)?;
            if let (Some(workout), Some(notes)) = (&mut workout, &row.notes) {
                let notes: Notes = serde_json::from_str(notes).map_err(Fail::internal)?;
                workout.notes = notes.workout;
                for (exercise, note) in workout.exercises.iter_mut().zip(notes.exercises) {
                    exercise.notes = note;
                }
            }
            items.push(Logged {
                uid: row.uid,
                workout,
            });
        }
        Ok(Log {
            relation: head.n.to_string(),
            items,
            after,
            more,
        })
    }

    /// Bit 0 is Monday, the day `monday` days since 1970 began.
    fn asks(&self) -> Answer<i64> {
        let query = "SELECT key, n, trainer, at, value, was, asked FROM slots WHERE asked <> 0 AND trainer <> 0";
        let mut asks = 0;
        // The oldest date that may still be changed: an ask for one before it is over.
        let yesterday = now() / DAY_MS - 1;
        for slot in self.all::<SlotRow>(query, vec![])? {
            let date = slot.key.strip_prefix("date:").and_then(check::date);
            if date.is_some_and(|day| day < yesterday) {
                continue;
            }
            asks |= 0x80;
            if let Some(day) = date {
                // Day 0 was a Thursday.
                asks |= 1 << (day + 3).rem_euclid(7);
                continue;
            }
            let (now, was) = (days(&slot.value)?, days(&slot.was)?);
            for (day, (now, was)) in now.iter().zip(&was).enumerate() {
                asks |= i64::from(now != was) << day;
            }
        }
        Ok(asks)
    }

    /// Bit 0 is Monday. `from_ms` is the midnight of the client's phone on the first day of coaching.
    fn summary(&self, from_ms: i64) -> Answer<Listed> {
        let query = "SELECT ended_ms AS v FROM workouts WHERE body IS NOT NULL ORDER BY started_ms DESC LIMIT 1";
        let last: Vec<Number> = self.all(query, vec![])?;
        let mut summary = Listed {
            last_ms: last.first().and_then(|r| r.v),
            week_of: self.meta()?.and_then(|m| m.week_of),
            asks: self.asks()?,
            ..Listed::default()
        };
        let Some(monday) = summary.week_of.as_deref().and_then(check::date) else {
            return Ok(summary);
        };
        let week = self.slot(WEEK)?;
        // When the plan of each day was last changed.
        let mut changed = [0; 7];
        if let Some(week) = &week {
            let (now, was) = (days(&week.value)?, days(&week.was)?);
            for (at, (now, was)) in changed.iter_mut().zip(now.iter().zip(&was)) {
                if now != was {
                    *at = week.at;
                }
            }
        }
        #[derive(Deserialize)]
        struct Day {
            day: usize,
            at: i64,
        }
        for one in self.all::<Day>("SELECT day, at FROM changed", vec![])? {
            if let Some(at) = changed.get_mut(one.day) {
                *at = (*at).max(one.at);
            }
        }
        if let Some(json) = week.and_then(|w| w.value).filter(|v| v != "null") {
            let plan: fit_plan::Plan = serde_json::from_str(&json).map_err(Fail::internal)?;
            for (day, routine) in plan.week_days().iter().enumerate().take(7) {
                summary.planned |= i64::from(routine.is_some()) << day;
            }
        }
        #[derive(Deserialize)]
        struct Dated {
            key: String,
            at: i64,
            value: Option<String>,
        }
        let query = "SELECT key, at, value FROM slots WHERE key >= 'date:' AND key < 'date;'";
        for dated in self.all::<Dated>(query, vec![])? {
            let day = dated.key.strip_prefix("date:").and_then(check::date);
            let Some(day) = day.map(|d| d - monday).filter(|d| (0..7).contains(d)) else {
                continue;
            };
            let at = &mut changed[day as usize];
            *at = (*at).max(dated.at);
            match dated.value.as_deref() {
                None => {}
                Some("null") => summary.planned &= !(1 << day),
                Some(_) => summary.planned |= 1 << day,
            }
        }
        #[derive(Deserialize)]
        struct Done {
            date: String,
            body: String,
        }
        // A day either side, for the phone's time zone.
        let query = "SELECT date, body FROM workouts WHERE started_ms >= ? AND started_ms < ? AND body IS NOT NULL";
        let (from, to) = ((monday - 1) * DAY_MS, (monday + 8) * DAY_MS);
        for done in self.all::<Done>(query, vec![int(from), int(to)])? {
            let workout: Workout = serde_json::from_str(&done.body).map_err(Fail::internal)?;
            if let Some(day) = check::date(&done.date).map(|d| d - monday) {
                if (0..7).contains(&day) && trained(&workout) {
                    summary.done |= 1 << day;
                }
            }
        }
        // What a day held before it was changed, the client was never asked to do. When their
        // phone last heard of it is not known, so a day goes by the date of the change on it,
        // counted from a midnight of theirs.
        let first_day = (from_ms + 14 * 3_600_000).div_euclid(DAY_MS);
        for (day, at) in (0..7).zip(changed) {
            let date = (at - from_ms).div_euclid(DAY_MS) + first_day;
            if date > monday + day && summary.done & (1 << day) == 0 {
                summary.planned &= !(1 << day);
            }
        }
        Ok(summary)
    }

    fn sync(&self, body: &[u8], head: &Head) -> Answer<Training> {
        let sync: Sync = serde_json::from_slice(body).map_err(|_| bad("request"))?;
        // Thursday was day 0.
        let monday = check::date(&sync.week_of).is_some_and(|d| (d + 3).rem_euclid(7) == 0);
        if sync.v > VERSION || !monday {
            return Err(bad("request"));
        }
        within(&sync.lists())?;
        self.client_has(sync.since)?;
        if !sync.changes.is_empty() {
            self.prune()?;
        }
        let lost = self.change(sync.changes, head)?;
        self.ask(sync.asks)?;
        // When the phone composed this, never later than it can have been. Removals first: one
        // that is also among the workouts is there, so a workout ranks just above a removal of the
        // same moment.
        let sent_ms = sync.sent_ms.clamp(0, now());
        if !sync.removed.is_empty() {
            let mut n = self.workout_n()?;
            let latest = now() + DAY_MS;
            for removed in sync.removed {
                let ok = check::id(&removed.uid) && (1..=latest).contains(&removed.started_ms);
                if !ok {
                    return Err(bad("removed workout"));
                }
                n += 1;
                self.removed(removed.started_ms, &removed.uid, n, 2 * sent_ms.max(1))?;
            }
        }
        self.workouts(sync.workouts, 2 * sent_ms + 1, head)?;
        for at_ms in sync.unweighed {
            self.run("DELETE FROM weights WHERE at_ms = ?", vec![int(at_ms)])?;
        }
        self.weights(sync.weights, head)?;
        // What an older app or service left from before the first day goes now.
        self.run(
            "DELETE FROM weights WHERE at_ms < ?",
            vec![int(head.from_ms)],
        )?;
        if self.meta()?.and_then(|m| m.week_of).as_deref() != Some(&sync.week_of) {
            let query = "UPDATE meta SET week_of = ? WHERE id = 1";
            self.run(query, vec![text(sync.week_of)])?;
        }
        self.training(sync.since, lost, head)
    }

    fn plan(&self, body: &[u8], head: &Head) -> Answer<Training> {
        let asked: PlanChanges = serde_json::from_slice(body).map_err(|_| bad("request"))?;
        if asked.v > VERSION {
            return Err(bad("request"));
        }
        within(&asked.lists())?;
        self.prune()?;
        let lost = self.change(asked.changes, head)?;
        self.training(asked.since, lost, head)
    }
}

#[durable_object]
pub struct Coaching {
    ctx: State,
}

impl Coaching {
    async fn answer(&self, mut req: Request, read: &Cell<usize>, written: &Cell<usize>) -> Answer {
        let head = req.headers().get("x-head")?.unwrap_or_default();
        let head: Head = serde_json::from_str(&head).map_err(Fail::internal)?;
        let url = req.url()?;
        let number = |name: &str| {
            let value = url.query_pairs().find(|(n, _)| n == name);
            value
                .and_then(|(_, v)| v.parse::<i64>().ok())
                .unwrap_or_default()
        };
        // The only wait: from here on nothing comes in between.
        let body = req.bytes().await?;
        let db = Db {
            state: &self.ctx,
            read,
            written,
        };
        db.setup()?;
        let meta = db.meta()?;
        if url.path() == "/end" {
            // A late end of an old relation leaves a newer one alone.
            if meta.is_none_or(|m| head.n >= m.n) {
                db.wipe()?;
                db.keep_meta(head.n, 0, head.n)?;
                let forget = Duration::from_millis(FORGET_MS);
                self.ctx.storage().set_alarm(forget).await?;
            }
            return Ok(Response::empty()?);
        }
        match meta {
            // Ended, or an older relation than the one kept here.
            Some(m) if head.n < m.n || head.n <= m.ended => {
                return Ok(Response::error("gone", 410)?)
            }
            Some(m) if head.n == m.n => {
                // Read from the database before what is shared was changed.
                if head.rev < m.rev {
                    return Ok(Response::error("changed", 409)?);
                }
                if head.rev > m.rev {
                    self.atomically(&db, |db| {
                        db.purge(&head)?;
                        db.keep_meta(head.n, head.rev, 0)
                    })?;
                }
            }
            // The first call of a relation: nothing of an earlier one stays.
            _ => {
                db.wipe()?;
                db.keep_meta(head.n, head.rev, 0)?;
            }
        }
        let response = match url.path() {
            "/sync" => {
                let training = self.atomically(&db, |db| db.sync(&body, &head))?;
                with_summary(Response::from_json(&training)?, &db.summary(head.from_ms)?)?
            }
            "/plan" => {
                let training = self.atomically(&db, |db| db.plan(&body, &head))?;
                with_summary(Response::from_json(&training)?, &db.summary(head.from_ms)?)?
            }
            "/read" => {
                if !head.trainer {
                    db.client_has(number("since"))?;
                }
                let training = db.training(number("since"), Vec::new(), &head)?;
                with_summary(Response::from_json(&training)?, &db.summary(head.from_ms)?)?
            }
            "/workouts" => Response::from_json(&db.log(number("after"), &head)?)?,
            _ => return Err(Fail::new(Code::NotFound)),
        };
        Ok(response)
    }

    /// Everything `work` writes, or nothing of it when it fails.
    fn atomically<T>(&self, db: &Db, work: impl FnOnce(&Db) -> Answer<T>) -> Answer<T> {
        let mut refused = None;
        let done = self.ctx.storage().transaction_sync(|| {
            work(db).map_err(|fail| {
                refused = Some(fail);
                worker::Error::RustError("refused".into())
            })
        });
        done.map_err(|e| refused.unwrap_or_else(|| e.into()))
    }
}

fn with_summary(response: Response, summary: &Listed) -> Answer {
    let summary = serde_json::to_string(summary).map_err(Fail::internal)?;
    response.headers().set("x-summary", &summary)?;
    Ok(response)
}

impl DurableObject for Coaching {
    fn new(ctx: State, _: Env) -> Self {
        Coaching { ctx }
    }

    async fn fetch(&self, req: Request) -> Result<Response> {
        let (read, written) = (Cell::new(0), Cell::new(0));
        let response = match self.answer(req, &read, &written).await {
            Ok(response) => response,
            Err(fail) => fail.respond("coach")?,
        };
        response.headers().set("x-read", &read.get().to_string())?;
        response
            .headers()
            .set("x-written", &written.get().to_string())?;
        Ok(response)
    }

    /// Set when a relation ends, to remove the last of it.
    async fn alarm(&self) -> Result<Response> {
        let read = Cell::new(0);
        let db = Db {
            state: &self.ctx,
            read: &read,
            written: &read,
        };
        // Not read is not ended: the error has the alarm tried again.
        let meta = db
            .setup()
            .and_then(|_| db.meta())
            .map_err(|fail| worker::Error::RustError(format!("coach alarm: {:?}", fail.code)))?;
        // A new relation may have started since.
        if meta.is_none_or(|m| m.ended >= m.n) {
            self.ctx.storage().delete_all().await?;
        }
        Response::empty()
    }
}
