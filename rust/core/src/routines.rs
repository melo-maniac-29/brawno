//! Routines: saved plans. Each is one JSON document, since it is only ever read and written whole.
use anyhow::{ensure, Context};
use rusqlite::{params, Connection, OptionalExtension};

use crate::db::{from_json, to_json};
use crate::{catalog, settings, workout, Result, Routine, Store};

pub(crate) fn all(db: &Connection) -> Result<Vec<Routine>> {
    let mut statement = db.prepare("SELECT id, data FROM routines ORDER BY position, id")?;
    let rows = statement.query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))?;
    rows.map(|row| {
        let (id, data) = row?;
        Ok(Routine {
            id,
            ..from_json(&data)?
        })
    })
    .collect()
}

pub(crate) fn find(db: &Connection, id: i64) -> Result<Option<Routine>> {
    let data: Option<String> = db
        .query_row("SELECT data FROM routines WHERE id = ?1", [id], |r| {
            r.get(0)
        })
        .optional()?;
    data.map(|d| {
        Ok(Routine {
            id,
            ..from_json(&d)?
        })
    })
    .transpose()
}

fn get(db: &Connection, id: i64) -> Result<Routine> {
    find(db, id)?.context("That workout does not exist")
}

/// What every saved routine must be.
fn check(db: &Connection, routine: &Routine) -> Result<()> {
    ensure!(!routine.name.trim().is_empty(), "Give the workout a name");
    for exercise in &routine.exercises {
        catalog::get(db, &exercise.exercise_id)?;
        for id in &exercise.alternatives {
            catalog::get(db, id)?;
        }
        for set in &exercise.sets {
            workout::refuse_negative(&set.target)?;
            ensure!(set.rest_s >= 0, "Rest cannot be negative");
            ensure!(
                set.reps_max.is_none_or(|n| n >= 0),
                "Numbers cannot be negative"
            );
        }
    }
    Ok(())
}

/// Warm up, then the workout, then the stretch; the order within each stays.
pub(crate) fn in_parts(routine: &mut Routine) {
    routine.exercises.sort_by_key(|e| e.section);
}

/// Inserts (id 0) at the end of the list, or replaces the routine with that id.
pub(crate) fn write(db: &Connection, mut routine: Routine) -> Result<i64> {
    routine.name = routine.name.trim().to_string();
    check(db, &routine)?;
    in_parts(&mut routine);
    if routine.id == 0 {
        db.execute(
            "INSERT INTO routines (position, data)
             SELECT ifnull(max(position), -1) + 1, ?1 FROM routines",
            [to_json(&routine)?],
        )?;
        return Ok(db.last_insert_rowid());
    }
    let changed = db.execute(
        "UPDATE routines SET data = ?1 WHERE id = ?2",
        params![to_json(&routine)?, routine.id],
    )?;
    ensure!(changed == 1, "That workout does not exist");
    Ok(routine.id)
}

impl Store {
    pub fn routines(&self) -> Result<Vec<Routine>> {
        all(&self.db)
    }

    pub fn save_routine(&mut self, routine: Routine) -> Result<i64> {
        let tx = self.db.transaction()?;
        let id = write(&tx, routine)?;
        settings::set_welcomed(&tx)?;
        tx.commit()?;
        Ok(id)
    }

    pub fn duplicate_routine(&mut self, id: i64) -> Result<i64> {
        let tx = self.db.transaction()?;
        let mut copy = get(&tx, id)?;
        copy.id = 0;
        copy.name.push_str(" copy");
        let id = write(&tx, copy)?;
        tx.commit()?;
        Ok(id)
    }

    pub fn delete_routine(&mut self, id: i64) -> Result<()> {
        let tx = self.db.savepoint()?;
        // A date the app gave it goes back to the week, which no longer has it either.
        tx.execute(
            "DELETE FROM day_changes WHERE app_routine_id = ?1 AND routine_id = ?1",
            [id],
        )?;
        let changed = tx.execute("DELETE FROM routines WHERE id = ?1", [id])?;
        ensure!(changed == 1, "That workout does not exist");
        tx.commit()?;
        Ok(())
    }

    /// Takes a copy just added out again, as when what added it is undone. It stays if anything
    /// has happened with it: changed, put in a plan or on a date, or trained.
    pub fn drop_unused_routine(&mut self, routine: Routine) -> Result<()> {
        let tx = self.db.savepoint()?;
        let id = routine.id;
        let used: bool = tx.query_row(
            "SELECT EXISTS (SELECT 1 FROM workouts WHERE routine_id = ?1)
                 OR EXISTS (SELECT 1 FROM week_days WHERE routine_id = ?1)
                 OR EXISTS (SELECT 1 FROM day_changes WHERE routine_id = ?1 OR app_routine_id = ?1)",
            [id],
            |r| r.get(0),
        )?;
        if !used && find(&tx, id)? == Some(routine) {
            tx.execute("DELETE FROM routines WHERE id = ?1", [id])?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn move_routine(&mut self, id: i64, to_index: usize) -> Result<()> {
        let tx = self.db.transaction()?;
        let mut ids: Vec<i64> = all(&tx)?.iter().map(|r| r.id).collect();
        let from = ids
            .iter()
            .position(|&x| x == id)
            .context("That workout does not exist")?;
        ids.remove(from);
        ids.insert(to_index.min(ids.len()), id);
        for (position, id) in ids.iter().enumerate() {
            tx.execute(
                "UPDATE routines SET position = ?1 WHERE id = ?2",
                params![position as i64, id],
            )?;
        }
        tx.commit()?;
        Ok(())
    }
}
