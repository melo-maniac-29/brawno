//! The body weight log.
use anyhow::ensure;
use rusqlite::params;

use crate::{BodyWeight, Result, Store};

/// The latest instant a date can be in the app: far beyond any real one.
pub(crate) const LAST_MS: i64 = 8_640_000_000_000_000;

pub(crate) fn check(grams: i64, at_ms: i64) -> Result<()> {
    ensure!((1..=1_000_000).contains(&grams), "Enter a weight");
    ensure!((0..=LAST_MS).contains(&at_ms), "That date is not valid");
    Ok(())
}

impl Store {
    pub fn add_body_weight(&mut self, grams: i64, at_ms: i64) -> Result<i64> {
        check(grams, at_ms)?;
        self.db.execute(
            "INSERT INTO body_weights (grams, at_ms) VALUES (?1, ?2)",
            [grams, at_ms],
        )?;
        Ok(self.db.last_insert_rowid())
    }

    pub fn change_body_weight(&mut self, weight: BodyWeight) -> Result<()> {
        check(weight.grams, weight.at_ms)?;
        let changed = self.db.execute(
            "UPDATE body_weights SET grams = ?2, at_ms = ?3 WHERE id = ?1",
            params![weight.id, weight.grams, weight.at_ms],
        )?;
        ensure!(changed == 1, "That weight does not exist");
        Ok(())
    }

    pub fn delete_body_weight(&mut self, id: i64) -> Result<()> {
        let changed = self
            .db
            .execute("DELETE FROM body_weights WHERE id = ?1", [id])?;
        ensure!(changed == 1, "That weight does not exist");
        Ok(())
    }

    /// Those measured in `[from_ms, to_ms)`, oldest first.
    pub fn body_weights(&self, from_ms: i64, to_ms: i64) -> Result<Vec<BodyWeight>> {
        let mut statement = self.db.prepare(
            "SELECT id, grams, at_ms FROM body_weights
             WHERE at_ms >= ?1 AND at_ms < ?2 ORDER BY at_ms, id",
        )?;
        let found = statement.query_map([from_ms, to_ms], |r| {
            Ok(BodyWeight {
                id: r.get(0)?,
                grams: r.get(1)?,
                at_ms: r.get(2)?,
            })
        })?;
        Ok(found.collect::<rusqlite::Result<_>>()?)
    }
}
