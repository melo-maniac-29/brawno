//! The trainer's side of personal training, in a file of its own: it holds other people's training,
//! so the app keeps it out of backups. Nothing of it is ever written into the person's own file.
//!
//! To show a client, [`Book::view`] builds a store in memory from what is held, so that weeks,
//! history and records are worked out by the same code as one's own.
use anyhow::{ensure, Context};
use brawno_api::coach as api;
use rusqlite::{params, Connection, OptionalExtension};
use serde_json::value::RawValue;

use crate::{
    coach::canonical,
    db::{from_json, migrate, to_json},
    weeks, CoachChange, CoachClient, CoachWaiting, CoachWeight, Plan, Result, Routine, Store, Week,
};

const MIGRATIONS: &[&str] = &[
    "
CREATE TABLE clients (
    relation TEXT PRIMARY KEY,
    account TEXT NOT NULL,
    data TEXT NOT NULL,
    seq INTEGER NOT NULL DEFAULT 0,
    after INTEGER NOT NULL DEFAULT 0,
    refused TEXT NOT NULL DEFAULT '[]',
    weight INTEGER
);
CREATE TABLE slots (
    relation TEXT NOT NULL REFERENCES clients (relation) ON DELETE CASCADE,
    key TEXT NOT NULL,
    data TEXT NOT NULL,
    PRIMARY KEY (relation, key)
);
CREATE TABLE workouts (
    relation TEXT NOT NULL REFERENCES clients (relation) ON DELETE CASCADE,
    started_ms INTEGER NOT NULL,
    uid TEXT NOT NULL,
    data TEXT NOT NULL,
    PRIMARY KEY (relation, uid)
);
CREATE TABLE changes (
    relation TEXT NOT NULL REFERENCES clients (relation) ON DELETE CASCADE,
    key TEXT NOT NULL,
    id TEXT NOT NULL,
    base INTEGER NOT NULL,
    value TEXT,
    as_week INTEGER NOT NULL,
    PRIMARY KEY (relation, key)
);
",
    "
ALTER TABLE clients ADD COLUMN weight_ms INTEGER;
",
];

/// The name of a week made for someone who had none.
const NEW_WEEK: &str = "My plan";

pub struct Book {
    db: Connection,
}

struct Pending {
    value: Option<String>,
    as_week: bool,
}

impl Book {
    pub fn open(path: &str) -> Result<Book> {
        let mut db = Connection::open(path).context("Could not open the database")?;
        db.execute_batch("PRAGMA foreign_keys = ON; PRAGMA secure_delete = ON;")?;
        migrate(&mut db, MIGRATIONS)?;
        Ok(Book { db })
    }

    /// Erases every client. For the end of a session and for another account. True when changes of
    /// their plans that were not sent went with them.
    pub fn wipe(&mut self) -> Result<bool> {
        let unsent = self
            .db
            .query_row("SELECT EXISTS (SELECT 1 FROM changes)", [], |r| r.get(0))?;
        self.db.execute("DELETE FROM clients", [])?;
        Ok(unsent)
    }

    /// Erases the clients held for anyone but `account`, who is signed in now.
    pub fn keep_only(&mut self, account: &str) -> Result<()> {
        self.db
            .execute("DELETE FROM clients WHERE account <> ?1", [account])?;
        Ok(())
    }

    fn there(&self, account: &str, relation: &str) -> Result<()> {
        let found: bool = self.db.query_row(
            "SELECT EXISTS (SELECT 1 FROM clients WHERE relation = ?1 AND account = ?2)",
            [relation, account],
            |r| r.get(0),
        )?;
        ensure!(found, "That client is gone");
        Ok(())
    }

    /// Takes in every page of the list of clients. Whoever is not in it is erased.
    pub fn save_clients(&mut self, account: &str, pages: &[String]) -> Result<()> {
        let pages = pages
            .iter()
            .map(|p| from_json::<api::Clients>(p))
            .collect::<Result<Vec<_>>>()?;
        ensure!(
            pages.last().is_some_and(|p| p.next.is_none()),
            "The list of clients is not whole"
        );
        let tx = self.db.transaction()?;
        tx.execute("DELETE FROM clients WHERE account <> ?1", [account])?;
        let mut there = Vec::new();
        for client in pages.iter().flat_map(|p| &p.items) {
            there.push(client.relation.clone());
            tx.execute(
                "INSERT INTO clients (relation, account, data) VALUES (?1, ?2, ?3)
                 ON CONFLICT (relation) DO UPDATE SET data = ?3",
                params![client.relation, account, to_json(client)?],
            )?;
        }
        let held: Vec<String> = tx
            .prepare("SELECT relation FROM clients")?
            .query_map([], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        for relation in held.iter().filter(|r| !there.contains(r)) {
            tx.execute("DELETE FROM clients WHERE relation = ?1", [relation])?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn forget(&mut self, account: &str, relation: &str) -> Result<()> {
        self.db.execute(
            "DELETE FROM clients WHERE relation = ?1 AND account = ?2",
            [relation, account],
        )?;
        Ok(())
    }

    pub fn clients(&self, account: &str) -> Result<Vec<CoachClient>> {
        let mut statement = self.db.prepare(
            "SELECT data, (SELECT count(*) FROM changes x WHERE x.relation = c.relation)
             FROM clients c WHERE account = ?1",
        )?;
        let rows = statement.query_map([account], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?))
        })?;
        rows.map(|row| {
            let (data, waiting) = row?;
            let client: api::Client = from_json(&data)?;
            Ok(CoachClient {
                relation: client.relation,
                account: client.person.id,
                name: client.person.name,
                from_ms: client.from_ms,
                last_trained: client.summary.last_trained,
                week_of: client.summary.week_of,
                planned: client.summary.planned,
                done: client.summary.done,
                asks: client.summary.asks,
                waiting,
            })
        })
        .collect()
    }

    /// What to read the training since, and the workouts after.
    pub fn cursors(&self, account: &str, relation: &str) -> Result<(i64, i64)> {
        self.there(account, relation)?;
        Ok(self.db.query_row(
            "SELECT seq, after FROM clients WHERE relation = ?1",
            [relation],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?)
    }

    /// The latest body weight the client shares.
    pub fn weight(&self, account: &str, relation: &str) -> Result<Option<CoachWeight>> {
        self.there(account, relation)?;
        let (grams, at_ms): (Option<i64>, Option<i64>) = self.db.query_row(
            "SELECT weight, weight_ms FROM clients WHERE relation = ?1",
            [relation],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        Ok(grams.map(|grams| CoachWeight { grams, at_ms }))
    }

    /// Takes in the training, and if `request` was sent, what became of it. An answer for another
    /// relation is left alone.
    pub fn apply_training(
        &mut self,
        account: &str,
        relation: &str,
        request: Option<&str>,
        answer: &str,
    ) -> Result<()> {
        let training: api::Training = from_json(answer)?;
        if training.relation != relation || self.there(account, relation).is_err() {
            return Ok(());
        }
        let tx = self.db.transaction()?;
        if let Some(request) = request {
            let sent: api::PlanChanges = from_json(request)?;
            let mut refused = Vec::new();
            for change in sent.changes {
                if training.lost.contains(&change.id) {
                    refused.push(change.key.clone());
                }
                tx.execute(
                    "DELETE FROM changes WHERE relation = ?1 AND id = ?2",
                    [relation, &change.id],
                )?;
            }
            tx.execute(
                "UPDATE clients SET refused = ?2 WHERE relation = ?1",
                [relation, &to_json(&refused)?],
            )?;
        }
        for slot in &training.slots {
            tx.execute(
                "INSERT OR REPLACE INTO slots (relation, key, data) VALUES (?1, ?2, ?3)",
                [relation, &slot.key, &to_json(slot)?],
            )?;
        }
        let weight = training.weights.first();
        tx.execute(
            "UPDATE clients SET seq = ?2, weight = ?3, weight_ms = ?4 WHERE relation = ?1",
            params![
                relation,
                training.seq,
                weight.map(|w| w.grams),
                weight.map(|w| w.at_ms)
            ],
        )?;
        // The list may still say that something is asked, from before this was read.
        tx.execute(
            "UPDATE clients SET data = json_set(data, '$.summary.asks', 0) WHERE relation = ?1
             AND NOT EXISTS (SELECT 1 FROM slots WHERE relation = ?1 AND json_extract(data, '$.asked'))",
            [relation],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Takes in one page of workouts. True when there is more.
    pub fn apply_log(&mut self, account: &str, relation: &str, answer: &str) -> Result<bool> {
        let log: api::Log = from_json(answer)?;
        if log.relation != relation || self.there(account, relation).is_err() {
            return Ok(false);
        }
        let tx = self.db.transaction()?;
        for item in &log.items {
            match &item.workout {
                Some(workout) => tx.execute(
                    "INSERT OR REPLACE INTO workouts (relation, started_ms, uid, data) VALUES (?1, ?2, ?3, ?4)",
                    params![relation, workout.started_ms, item.uid, to_json(workout)?],
                )?,
                None => tx.execute(
                    "DELETE FROM workouts WHERE relation = ?1 AND uid = ?2",
                    params![relation, item.uid],
                )?,
            };
        }
        tx.execute(
            "UPDATE clients SET after = ?2 WHERE relation = ?1",
            params![relation, log.after],
        )?;
        tx.commit()?;
        Ok(log.more)
    }

    fn slot(&self, relation: &str, key: &str) -> Result<Option<api::Slot>> {
        let data: Option<String> = self
            .db
            .query_row(
                "SELECT data FROM slots WHERE relation = ?1 AND key = ?2",
                [relation, key],
                |r| r.get(0),
            )
            .optional()?;
        data.map(|d| from_json(&d)).transpose()
    }

    /// What a slot says here: the change waiting to be sent, or what the service told.
    fn value(&self, relation: &str, key: &str) -> Result<Option<Pending>> {
        let pending = self
            .db
            .query_row(
                "SELECT value, as_week FROM changes WHERE relation = ?1 AND key = ?2",
                [relation, key],
                |r| {
                    Ok(Pending {
                        value: r.get(0)?,
                        as_week: r.get(1)?,
                    })
                },
            )
            .optional()?;
        if pending.is_some() {
            return Ok(pending);
        }
        self.slot(relation, key)?
            .map(|slot| {
                Ok(Pending {
                    value: slot.value.map(|v| canonical(v.get())).transpose()?,
                    as_week: slot.as_week,
                })
            })
            .transpose()
    }

    /// What waits to be sent, and what the client asks to have back, on `today` of this phone.
    pub fn waiting(&self, account: &str, relation: &str, today: &str) -> Result<CoachWaiting> {
        self.there(account, relation)?;
        let waiting = self
            .db
            .prepare("SELECT key FROM changes WHERE relation = ?1 ORDER BY key")?
            .query_map([relation], |r| r.get(0))?
            .collect::<rusqlite::Result<Vec<String>>>()?;
        let refused: String = self.db.query_row(
            "SELECT refused FROM clients WHERE relation = ?1",
            [relation],
            |r| r.get(0),
        )?;
        // The service takes no change of a date before yesterday, so no ask for one is left.
        let yesterday: String = self
            .db
            .query_row("SELECT date(?1, '-1 day')", [today], |r| r.get(0))?;
        let over = |key: &str| {
            key.strip_prefix("date:")
                .is_some_and(|date| date < yesterday.as_str())
        };
        let (mut asked, mut asks) = (Vec::new(), Vec::new());
        let mut statement = self
            .db
            .prepare("SELECT data FROM slots WHERE relation = ?1 ORDER BY key")?;
        for data in statement.query_map([relation], |r| r.get::<_, String>(0))? {
            let slot: api::Slot = from_json(&data?)?;
            if slot.asked && !waiting.contains(&slot.key) && !over(&slot.key) {
                asked.push(slot.key.clone());
                asks.push(self.asked_back(relation, slot)?);
            }
        }
        Ok(CoachWaiting {
            waiting,
            refused: from_json(&refused)?,
            asked,
            asks,
        })
    }

    fn asked_back(&self, relation: &str, slot: api::Slot) -> Result<CoachChange> {
        let plan =
            |value: &Option<Box<RawValue>>| value.as_ref().map(|v| canonical(v.get())).transpose();
        let (was, value) = (plan(&slot.was)?, plan(&slot.value)?);
        let days = Store::changed_days(
            &slot.key,
            (was.as_deref(), slot.was_as_week),
            (value.as_deref(), slot.as_week),
            |day| {
                let week = self.value(relation, api::WEEK)?.and_then(|p| p.value);
                let Some(week) = week else { return Ok(None) };
                let plan: fit_plan::Plan = from_json(&week)?;
                let at = plan.week_days().get(usize::from(day)).copied().flatten();
                Ok(at.and_then(|i| plan.routines.get(i as usize).map(|r| r.name.clone())))
            },
        )?;
        Ok(CoachChange {
            key: slot.key,
            version: slot.version,
            at_ms: slot.at,
            asked: true,
            seen: false,
            days,
        })
    }

    /// The next request to the client's plan, or nothing when nothing waits.
    pub fn compose(&self, account: &str, relation: &str) -> Result<Option<String>> {
        let (since, _) = self.cursors(account, relation)?;
        let mut statement = self.db.prepare(
            "SELECT key, id, base, value, as_week FROM changes WHERE relation = ?1
             ORDER BY key DESC LIMIT ?2",
        )?;
        let rows = statement.query_map(params![relation, api::MAX_CHANGES as i64], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, i64>(2)?,
                r.get::<_, Option<String>>(3)?,
                r.get::<_, bool>(4)?,
            ))
        })?;
        let mut changes = Vec::new();
        for row in rows {
            let (key, id, base, value, as_week) = row?;
            let value = value
                .filter(|v| v != "null")
                .map(serde_json::value::RawValue::from_string)
                .transpose()?;
            changes.push(api::Change {
                id,
                key,
                base,
                value,
                as_week,
            });
        }
        if changes.is_empty() {
            return Ok(None);
        }
        Ok(Some(to_json(&api::PlanChanges {
            v: api::VERSION,
            relation: relation.to_string(),
            since,
            changes,
        })?))
    }

    /// Notes a change to be sent. One waits for each key: the newer one takes its place.
    fn queue(
        &mut self,
        relation: &str,
        key: &str,
        value: Option<String>,
        as_week: bool,
    ) -> Result<()> {
        let version = self.slot(relation, key)?.map_or(0, |s| s.version);
        let waiting: Option<i64> = self
            .db
            .query_row(
                "SELECT base FROM changes WHERE relation = ?1 AND key = ?2",
                [relation, key],
                |r| r.get(0),
            )
            .optional()?;
        self.db.execute(
            "INSERT OR REPLACE INTO changes (relation, key, id, base, value, as_week)
             VALUES (?1, ?2, lower(hex(randomblob(16))), ?3, ?4, ?5)",
            params![relation, key, waiting.unwrap_or(version), value, as_week],
        )?;
        Ok(())
    }

    /// A store of the client's week, dates and workouts, in memory. The shipped exercises are
    /// `own`'s; what the trainer made themselves is not in it.
    pub fn view(&self, own: &Store, account: &str, relation: &str) -> Result<Store> {
        self.there(account, relation)?;
        let mut view = Store::open(":memory:")?;
        copy_catalog(&own.db, &view.db)?;
        let data: String = self.db.query_row(
            "SELECT data FROM clients WHERE relation = ?1",
            [relation],
            |r| r.get(0),
        )?;
        let client: api::Client = from_json(&data)?;
        let since: String = view.db.query_row(
            "SELECT date(?1 / 1000, 'unixepoch', 'localtime')",
            [client.from_ms],
            |r| r.get(0),
        )?;
        let week = self.value(relation, api::WEEK)?.and_then(|p| p.value);
        view.coach_put_week(week.as_deref().filter(|v| *v != "null"), &since, None)?;
        let mut statement = self.db.prepare(
            "SELECT key FROM slots WHERE relation = ?1 AND key >= 'date:' AND key < 'date;'
             UNION SELECT key FROM changes WHERE relation = ?1 AND key >= 'date:' AND key < 'date;'",
        )?;
        for key in statement.query_map([relation], |r| r.get::<_, String>(0))? {
            let key = key?;
            let Some(slot) = self.value(relation, &key)?.filter(|p| !p.as_week) else {
                continue;
            };
            let date = key.trim_start_matches("date:").to_string();
            let routine = match slot.value.as_deref().filter(|v| *v != "null") {
                Some(value) => view.coach_routines(value, None)?.1.first().copied(),
                None => None,
            };
            view.set_date(date, routine)?;
        }
        let mut statement = self
            .db
            .prepare("SELECT data FROM workouts WHERE relation = ?1 ORDER BY started_ms, uid")?;
        let routines = view.routines()?;
        let tx = view.db.transaction()?;
        for data in statement.query_map([relation], |r| r.get::<_, String>(0))? {
            add_workout(&tx, &routines, &from_json(&data?)?)?;
        }
        tx.commit()?;
        Ok(view)
    }

    /// The client's week as it is here, to be changed and queued. One who had none gets one.
    fn week_of(view: &mut Store, today: &str) -> Result<Week> {
        if let Some(week) = weeks::all(&view.db)?.into_iter().find(|w| w.active) {
            return Ok(week);
        }
        let id = view.save_week(
            Week {
                id: 0,
                name: NEW_WEEK.into(),
                days: vec![None; 7],
                active: false,
            },
            today.to_string(),
        )?;
        view.use_week(id, today.to_string())?;
        weeks::all(&view.db)?
            .into_iter()
            .find(|w| w.id == id)
            .context("That plan does not exist")
    }

    fn queue_week(&mut self, relation: &str, view: &Store) -> Result<()> {
        let value = view.coach_week_value(true)?;
        self.queue(relation, api::WEEK, Some(value), false)
    }

    /// Puts a routine of the trainer's (as `own` knows it) on a day of the client's week, or rest.
    pub fn set_day(
        &mut self,
        own: &Store,
        account: &str,
        relation: &str,
        day: u8,
        routine: Option<Routine>,
        today: &str,
    ) -> Result<()> {
        ensure!(day < 7, "A plan has 7 days");
        let mut view = self.view(own, account, relation)?;
        let routine = match routine {
            Some(routine) => {
                let value = own.coach_routine_value(routine, true)?;
                view.coach_routines(&value, None)?.1.first().copied()
            }
            None => None,
        };
        let mut week = Self::week_of(&mut view, today)?;
        week.days[usize::from(day)] = routine;
        view.save_week(week, today.to_string())?;
        self.queue_week(relation, &view)
    }

    /// Two days swap places.
    pub fn swap(
        &mut self,
        own: &Store,
        account: &str,
        relation: &str,
        a: u8,
        b: u8,
        today: &str,
    ) -> Result<()> {
        ensure!(a < 7 && b < 7, "A plan has 7 days");
        let mut view = self.view(own, account, relation)?;
        let mut week = Self::week_of(&mut view, today)?;
        week.days.swap(usize::from(a), usize::from(b));
        view.save_week(week, today.to_string())?;
        self.queue_week(relation, &view)
    }

    /// The exercises of one of the client's routines, as the view numbers it, changed.
    pub fn save_routine(
        &mut self,
        own: &Store,
        account: &str,
        relation: &str,
        routine: Routine,
    ) -> Result<()> {
        ensure!(!routine.exercises.is_empty(), "Add an exercise first");
        let mut view = self.view(own, account, relation)?;
        ensure!(routine.id != 0, "That workout does not exist");
        copy_missing(&own.db, &view.db, &routine)?;
        view.save_routine(routine)?;
        self.queue_week(relation, &view)
    }

    /// Gives a whole week: a saved one of the trainer's or a plan, as `own` knows its routines.
    pub fn give(&mut self, own: &Store, account: &str, relation: &str, plan: Plan) -> Result<()> {
        self.there(account, relation)?;
        let spread;
        let week: &[Option<u32>] = if plan.week.is_empty() {
            spread = fit_plan::spread(plan.days, plan.routines.len());
            &spread
        } else {
            &plan.week
        };
        // Only the routines its days use.
        let mut used: Vec<u32> = Vec::new();
        let mut days = Vec::new();
        for day in week {
            days.push(day.map(|i| match used.iter().position(|u| *u == i) {
                Some(at) => at as u32,
                None => {
                    used.push(i);
                    (used.len() - 1) as u32
                }
            }));
        }
        let routines = used
            .iter()
            .map(|i| {
                plan.routines
                    .get(*i as usize)
                    .cloned()
                    .context("That day has no workout")
            })
            .collect::<Result<Vec<_>>>()?;
        let count = days.iter().flatten().count() as i64;
        ensure!(count > 0, "Add a day first");
        let value = own.coach_plan(&plan.title, routines, days, count, true)?;
        self.queue(relation, api::WEEK, Some(value), false)
    }

    /// Takes a date's own change back, so that the week says what is done.
    pub fn as_week(&mut self, account: &str, relation: &str, date: &str) -> Result<()> {
        self.there(account, relation)?;
        ensure!(weeks::is_date(date), "That date is not valid");
        self.queue(relation, &format!("date:{date}"), None, true)
    }

    /// The answer to "ask for it back": what was there again, or no.
    pub fn answer(
        &mut self,
        account: &str,
        relation: &str,
        key: &str,
        give_back: bool,
    ) -> Result<()> {
        self.there(account, relation)?;
        let slot = self.slot(relation, key)?.context("That change is gone")?;
        ensure!(
            !give_back || slot.asked,
            "The plan has changed since, so nothing was given back"
        );
        let (value, as_week) = if give_back {
            (slot.was, slot.was_as_week)
        } else {
            (slot.value, slot.as_week)
        };
        let value = match value {
            Some(value) => Some(canonical(value.get())?),
            None => (!as_week).then(|| "null".to_string()),
        };
        self.queue(relation, key, value, as_week)
    }
}

const COLUMNS: &str =
    "uid, id, name, kind, muscle_group, muscles, mistakes, clip_id, common, custom, equipment";

fn copy_catalog(from: &Connection, to: &Connection) -> Result<()> {
    to.execute_batch("BEGIN")?;
    copy_exercises(from, to, "custom = 0", [])?;
    to.execute_batch("COMMIT")?;
    Ok(())
}

/// The trainer's own exercises that a routine of a client's now uses.
fn copy_missing(from: &Connection, to: &Connection, routine: &Routine) -> Result<()> {
    for exercise in &routine.exercises {
        for id in exercise.alternatives.iter().chain([&exercise.exercise_id]) {
            let there: bool = to.query_row(
                "SELECT EXISTS (SELECT 1 FROM exercises WHERE id = ?1)",
                [id],
                |r| r.get(0),
            )?;
            if !there {
                copy_exercises(from, to, "id = ?1", [id])?;
            }
        }
    }
    Ok(())
}

fn copy_exercises(
    from: &Connection,
    to: &Connection,
    which: &str,
    values: impl rusqlite::Params,
) -> Result<()> {
    let mut read = from.prepare(&format!("SELECT {COLUMNS} FROM exercises WHERE {which}"))?;
    let mut write = to.prepare(&format!(
        "INSERT INTO exercises ({COLUMNS}) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)"
    ))?;
    let mut rows = read.query(values)?;
    while let Some(row) = rows.next()? {
        for i in 0..11 {
            write.raw_bind_parameter(i + 1, row.get::<_, rusqlite::types::Value>(i)?)?;
        }
        write.raw_execute()?;
    }
    Ok(())
}

fn add_workout(db: &Connection, routines: &[Routine], workout: &api::Workout) -> Result<()> {
    let routine = routines
        .iter()
        .find(|r| r.name == workout.name)
        .map(|r| r.id);
    db.execute(
        "INSERT INTO workouts (uid, routine_id, name, notes, started_ms, ended_ms)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![
            workout.uid,
            routine,
            workout.name,
            workout.notes.as_deref().unwrap_or_default(),
            workout.started_ms,
            workout.ended_ms
        ],
    )?;
    let id = db.last_insert_rowid();
    for (position, exercise) in workout.exercises.iter().enumerate() {
        // One the client made: known by its name and what its sets say.
        let kind = match exercise.sets.first() {
            Some(s) if s.metres.is_some() => "\"DistanceDuration\"",
            Some(s) if s.seconds.is_some() => "\"Duration\"",
            Some(s) if s.weight_g.is_some() => "\"WeightReps\"",
            _ => "\"BodyweightReps\"",
        };
        db.execute(
            "INSERT OR IGNORE INTO exercises (id, name, kind, muscles, mistakes, custom)
             VALUES (?1, ?2, ?3, '[]', '[]', 1)",
            params![exercise.id, exercise.name, kind],
        )?;
        db.execute(
            "INSERT INTO workout_exercises
                 (workout_id, position, slot, exercise_id, planned_exercise_id, notes, alternatives,
                  section, skipped)
             VALUES (?1, ?2, ?2, ?3, ?3, ?4, '[]', ?5, ?6)",
            params![
                id,
                position as i64,
                exercise.id,
                exercise.notes.as_deref().unwrap_or_default(),
                to_json(&crate::plans::part_from(exercise.part))?,
                exercise.sets.is_empty()
            ],
        )?;
        let entry = db.last_insert_rowid();
        for (position, set) in exercise.sets.iter().enumerate() {
            let set_type = crate::plans::set_type_from(match set.set_type.as_str() {
                "warm-up" => fit_plan::SetType::WarmUp,
                "drop" => fit_plan::SetType::Drop,
                "failure" => fit_plan::SetType::Failure,
                _ => fit_plan::SetType::Normal,
            });
            db.execute(
                "INSERT INTO workout_sets (workout_exercise_id, position, set_type, weight_grams,
                     reps, duration_s, distance_m, rest_s, done_at_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, 0, ?8)",
                params![
                    entry,
                    position as i64,
                    to_json(&set_type)?,
                    set.weight_g,
                    set.reps,
                    set.seconds,
                    set.metres,
                    workout.ended_ms
                ],
            )?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_version_1_file_with_data_keeps_the_weight_and_gets_its_date_with_the_next_reading() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("clients.db");
        let path = path.to_str().unwrap();
        let mut db = Connection::open(path).unwrap();
        migrate(&mut db, &MIGRATIONS[..1]).unwrap();
        db.execute_batch(
            "INSERT INTO clients (relation, account, data, seq, weight) VALUES ('1', 't', '{}', 3, 72500);",
        )
        .unwrap();
        drop(db);

        let mut book = Book::open(path).unwrap();
        let old = book.weight("t", "1").unwrap().unwrap();
        assert_eq!((old.grams, old.at_ms), (72500, None));
        let read = r#"{"relation":"1","seq":4,"slots":[],"log":[],"lost":[],
            "weights":[{"at_ms":86400000,"grams":73000},{"at_ms":1000,"grams":70000}]}"#;
        book.apply_training("t", "1", None, read).unwrap();
        let new = book.weight("t", "1").unwrap().unwrap();
        assert_eq!((new.grams, new.at_ms), (73000, Some(86400000)));
    }
}
