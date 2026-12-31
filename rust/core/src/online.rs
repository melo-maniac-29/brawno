//! What the online part keeps on the phone. The rules of the service are not here.
use anyhow::Context;
use rusqlite::{params, OptionalExtension};

use crate::{Outgoing, Result, Store};

impl Store {
    /// Puts a change at the end of the queue. It gets its own `id` and `write_id`.
    pub fn outbox_add(&mut self, change: Outgoing) -> Result<Outgoing> {
        let (id, write_id) = self.db.query_row(
            "INSERT INTO outbox (account, method, path, body, label) VALUES (?1, ?2, ?3, ?4, ?5)
             RETURNING id, write_id",
            params![
                change.account,
                change.method,
                change.path,
                change.body,
                change.label
            ],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        Ok(Outgoing {
            id,
            write_id,
            attempts: 0,
            failed: None,
            ..change
        })
    }

    /// An account's changes, oldest first.
    pub fn outbox(&self, account: &str) -> Result<Vec<Outgoing>> {
        let mut query = self.db.prepare(
            "SELECT id, write_id, account, method, path, body, label, attempts, failed
             FROM outbox WHERE account = ?1 ORDER BY id",
        )?;
        let rows = query.query_map([account], |r| {
            Ok(Outgoing {
                id: r.get(0)?,
                write_id: r.get(1)?,
                account: r.get(2)?,
                method: r.get(3)?,
                path: r.get(4)?,
                body: r.get(5)?,
                label: r.get(6)?,
                attempts: r.get(7)?,
                failed: r.get(8)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn outbox_attempt(&mut self, id: i64) -> Result<()> {
        self.db.execute(
            "UPDATE outbox SET attempts = attempts + 1 WHERE id = ?1",
            [id],
        )?;
        Ok(())
    }

    /// Given up, and kept so that the person can see why.
    pub fn outbox_fail(&mut self, id: i64, reason: &str) -> Result<()> {
        self.db.execute(
            "UPDATE outbox SET failed = ?2 WHERE id = ?1",
            params![id, reason],
        )?;
        Ok(())
    }

    pub fn outbox_remove(&mut self, id: i64) -> Result<()> {
        self.db.execute("DELETE FROM outbox WHERE id = ?1", [id])?;
        Ok(())
    }

    pub fn outbox_clear(&mut self) -> Result<()> {
        self.db.execute("DELETE FROM outbox", [])?;
        Ok(())
    }

    fn uid(&self, week: bool, id: i64) -> Result<String> {
        let table = if week { "weeks" } else { "routines" };
        self.db
            .query_row(
                &format!("SELECT uid FROM {table} WHERE id = ?1"),
                [id],
                |r| r.get(0),
            )
            .optional()?
            .context(if week {
                "That plan does not exist"
            } else {
                "That workout does not exist"
            })
    }

    /// The plan this routine or week was published as.
    pub fn published(&self, account: &str, week: bool, id: i64) -> Result<Option<String>> {
        Ok(self
            .db
            .query_row(
                "SELECT plan_id FROM published WHERE account = ?1 AND week = ?2 AND uid = ?3",
                params![account, week, self.uid(week, id)?],
                |r| r.get(0),
            )
            .optional()?)
    }

    /// The same, giving it an id first if it has none.
    pub fn publish_id(&mut self, account: &str, week: bool, id: i64) -> Result<String> {
        let uid = self.uid(week, id)?;
        self.db.execute(
            "INSERT OR IGNORE INTO published (account, week, uid) VALUES (?1, ?2, ?3)",
            params![account, week, uid],
        )?;
        self.published(account, week, id)?
            .context("The plan has no id")
    }

    /// The service never takes an id again, so publishing anew gets another.
    pub fn unpublished(&mut self, plan_id: &str) -> Result<()> {
        self.db
            .execute("DELETE FROM published WHERE plan_id = ?1", [plan_id])?;
        Ok(())
    }

    pub fn counted(&self, account: &str, plan_id: &str) -> Result<bool> {
        Ok(self.db.query_row(
            "SELECT EXISTS (SELECT 1 FROM counted WHERE account = ?1 AND plan_id = ?2)",
            [account, plan_id],
            |r| r.get(0),
        )?)
    }

    /// The planned workouts kept for `account`, each as the service gave it.
    pub fn meets(&self, account: &str) -> Result<Vec<String>> {
        let mut query = self
            .db
            .prepare("SELECT meet FROM meets WHERE account = ?1 ORDER BY id")?;
        let rows = query.query_map([account], |r| r.get(0))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn meet_save(&mut self, account: &str, id: &str, meet: &str) -> Result<()> {
        self.db.execute(
            "INSERT INTO meets (account, id, meet) VALUES (?1, ?2, ?3)
             ON CONFLICT (account, id) DO UPDATE SET meet = excluded.meet",
            [account, id, meet],
        )?;
        Ok(())
    }

    pub fn meet_remove(&mut self, account: &str, id: &str) -> Result<()> {
        self.db.execute(
            "DELETE FROM meets WHERE account = ?1 AND id = ?2",
            [account, id],
        )?;
        Ok(())
    }

    /// Signing out: nothing of them stays on the phone.
    pub fn meets_clear(&mut self) -> Result<()> {
        self.db.execute("DELETE FROM meets", [])?;
        Ok(())
    }

    pub fn set_counted(&mut self, account: &str, plan_id: &str, counted: bool) -> Result<()> {
        let query = if counted {
            "INSERT OR IGNORE INTO counted (account, plan_id) VALUES (?1, ?2)"
        } else {
            "DELETE FROM counted WHERE account = ?1 AND plan_id = ?2"
        };
        self.db.execute(query, [account, plan_id])?;
        Ok(())
    }
}
