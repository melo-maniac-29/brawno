//! The user's choices, kept as one row.
use std::collections::BTreeMap;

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

pub(crate) fn put(db: &Connection, settings: &Settings) -> Result<()> {
    db.execute(
        "INSERT INTO settings (id, data) VALUES (1, ?1)
         ON CONFLICT (id) DO UPDATE SET data =
             CASE WHEN json_extract(data, '$.notes_cleared') IS NULL THEN ?1
             ELSE json_set(?1, '$.notes_cleared', json(json_extract(data, '$.notes_cleared'))) END",
        [to_json(settings)?],
    )?;
    Ok(())
}

/// For each exercise whose notes were cleared, the start of the workout it was done in: notes of
/// earlier ones do not come along. It is kept beside the settings, which the app saves whole.
pub(crate) fn notes_cleared(db: &Connection) -> Result<BTreeMap<String, i64>> {
    let data: Option<Option<String>> = db
        .query_row(
            "SELECT json_extract(data, '$.notes_cleared') FROM settings WHERE id = 1",
            [],
            |r| r.get(0),
        )
        .optional()?;
    data.flatten()
        .map_or_else(|| Ok(BTreeMap::new()), |d| from_json(&d))
}

pub(crate) fn set_notes_cleared(db: &Connection, cleared: &BTreeMap<String, i64>) -> Result<()> {
    put(db, &get(db)?)?;
    db.execute(
        "UPDATE settings SET data = json_set(data, '$.notes_cleared', json(?1)) WHERE id = 1",
        [to_json(cleared)?],
    )?;
    Ok(())
}

pub(crate) fn clear_note(db: &Connection, exercise_id: &str, since_ms: i64) -> Result<()> {
    let mut cleared = notes_cleared(db)?;
    cleared.insert(exercise_id.into(), since_ms);
    set_notes_cleared(db, &cleared)
}

/// Called in the same transaction as what the person did, so the two are never apart.
pub(crate) fn set_welcomed(db: &Connection) -> Result<()> {
    let settings = get(db)?;
    if settings.welcomed {
        return Ok(());
    }
    put(
        db,
        &Settings {
            welcomed: true,
            ..settings
        },
    )
}

impl Store {
    pub fn settings(&self) -> Result<Settings> {
        get(&self.db)
    }

    /// Saves them and says what was saved: steps of 5 kg mean nothing once weights are in pounds.
    pub fn save_settings(&mut self, mut settings: Settings) -> Result<Settings> {
        ensure!(settings.rest_s >= 0, "Rest cannot be negative");
        ensure!(
            settings.bar_grams.is_none_or(|bar| bar > 0),
            "A bar weighs something"
        );
        if get(&self.db)?.pounds != settings.pounds {
            settings.weight_steps.clear();
            settings.bar_grams = None;
        }
        put(&self.db, &settings)?;
        Ok(settings)
    }

    /// The settings, with these units if none were ever saved: the phone's region picks the units
    /// the app starts with, and after that they are the person's choice.
    pub fn first_settings(&mut self, pounds: bool, miles: bool) -> Result<Settings> {
        let tx = self.db.transaction()?;
        tx.execute(
            "INSERT OR IGNORE INTO settings (id, data) VALUES (1, ?1)",
            [to_json(&Settings {
                pounds,
                miles,
                ..Settings::default()
            })?],
        )?;
        let settings = get(&tx)?;
        tx.commit()?;
        Ok(settings)
    }
}
