//! The user's choices, kept as one row.
use anyhow::ensure;
use rusqlite::{Connection, OptionalExtension};

use crate::db::{from_json, to_json};
use crate::{Result, Settings, Store};

pub(crate) fn get(db: &Connection) -> Result<Settings> {
    let data: Option<String> = db
        .query_row("SELECT data FROM settings WHERE id = 1", [], |r| r.get(0))
        .optional()?;
    data.map_or_else(|| Ok(Settings::default()), |d| from_json(&d))
}

impl Store {
    pub fn settings(&self) -> Result<Settings> {
        get(&self.db)
    }

    pub fn save_settings(&mut self, settings: Settings) -> Result<()> {
        ensure!(settings.rest_s >= 0, "Rest cannot be negative");
        self.db.execute(
            "INSERT INTO settings (id, data) VALUES (1, ?1)
             ON CONFLICT (id) DO UPDATE SET data = ?1",
            [to_json(&settings)?],
        )?;
        Ok(())
    }
}
