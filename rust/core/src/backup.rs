//! Backup, restore and CSV. The file has its own shape, described in docs/backup-format.md, so the
//! database and the app can change without changing it. A file is never trusted: it is checked whole
//! before anything is touched.
use std::collections::{BTreeMap, HashMap, HashSet};

use anyhow::{anyhow, ensure, Context};
use fit_plan as file;
use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};

use crate::body::{self, LAST_MS};
use crate::db::from_json;
use crate::plans::{kind_from, kind_to, part_from, part_to, set_type_from, set_type_to};
use crate::state::{ExerciseRow, SetRow, State};
use crate::{
    catalog, history, routines, settings, weeks, BackupSummary, NewExercise, PlannedSet, Result,
    Routine, RoutineExercise, Section, SetType, Settings, Store, Theme, Values, Week,
    WorkoutPerson,
};

/// The newest format this code reads. A file is written as the oldest one that holds it whole.
const FORMAT: u32 = 3;
/// Far above what ten years of daily training make.
const MAX_BYTES: usize = 64 * 1024 * 1024;

const NOT_A_BACKUP: &str = "This file is not a backup";
const DAMAGED: &str = "This backup is damaged";

#[derive(Serialize, Deserialize)]
struct Backup {
    format: u32,
    made_ms: i64,
    settings: FileSettings,
    exercises: Vec<FileExercise>,
    routines: Vec<FileRoutine>,
    workouts: Vec<FileWorkout>,
    body_weight: Vec<FileWeight>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    weeks: Vec<FileWeek>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    day_changes: Vec<FileDayChange>,
}

/// Read first, so another kind of file, or a newer one, says so.
#[derive(Deserialize)]
struct Header {
    format: u32,
    #[serde(rename = "made_ms")]
    _made_ms: i64,
}

#[derive(Serialize, Deserialize)]
#[serde(default)]
struct FileSettings {
    theme: FileTheme,
    pounds: bool,
    miles: bool,
    rest_s: i64,
    keep_awake: bool,
    female_body: bool,
    welcomed: bool,
    no_alerts: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    training_alert: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    bar_grams: Option<i64>,
    /// Exercises named as elsewhere in the file.
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    weight_steps: BTreeMap<String, i64>,
    /// Since when the notes of an exercise were cleared, named the same way.
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    notes_cleared: BTreeMap<String, i64>,
}

impl Default for FileSettings {
    fn default() -> Self {
        Settings::default().into()
    }
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
enum FileTheme {
    System,
    Dark,
    Light,
}

impl From<Settings> for FileSettings {
    fn from(s: Settings) -> Self {
        FileSettings {
            theme: match s.theme {
                Theme::System => FileTheme::System,
                Theme::Dark => FileTheme::Dark,
                Theme::Light => FileTheme::Light,
            },
            pounds: s.pounds,
            miles: s.miles,
            rest_s: s.rest_s,
            keep_awake: s.keep_awake,
            female_body: s.female_body,
            welcomed: s.welcomed,
            no_alerts: s.no_alerts,
            training_alert: s.training_alert,
            bar_grams: s.bar_grams,
            // Filled in once the exercises have their names.
            weight_steps: BTreeMap::new(),
            notes_cleared: BTreeMap::new(),
        }
    }
}

impl From<FileSettings> for Settings {
    fn from(c: FileSettings) -> Self {
        Settings {
            theme: match c.theme {
                FileTheme::System => Theme::System,
                FileTheme::Dark => Theme::Dark,
                FileTheme::Light => Theme::Light,
            },
            pounds: c.pounds,
            miles: c.miles,
            rest_s: c.rest_s,
            keep_awake: c.keep_awake,
            female_body: c.female_body,
            welcomed: c.welcomed,
            no_alerts: c.no_alerts,
            training_alert: c.training_alert,
            // A file from elsewhere may say anything.
            bar_grams: c.bar_grams.filter(|&bar| bar > 0),
            weight_steps: c.weight_steps.into_iter().collect(),
        }
    }
}

/// An exercise the person made.
#[derive(Serialize, Deserialize)]
struct FileExercise {
    uid: String,
    name: String,
    kind: file::Kind,
    muscle: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    movement: Option<String>,
    /// Deleted by the person, but history still uses it.
    #[serde(default, skip_serializing_if = "is_false")]
    hidden: bool,
}

fn is_false(value: &bool) -> bool {
    !value
}

#[derive(Serialize, Deserialize)]
struct FileRoutine {
    uid: String,
    name: String,
    exercises: Vec<FileEntry<FileTarget>>,
}

#[derive(Serialize, Deserialize)]
struct FileWorkout {
    uid: String,
    name: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    notes: String,
    started_ms: i64,
    ended_ms: i64,
    /// The routine it was started from.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    routine: Option<String>,
    #[serde(default, skip_serializing_if = "is_false")]
    routine_deleted: bool,
    exercises: Vec<FileEntry<FileSet>>,
    /// Who it was trained with.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    with: Vec<WorkoutPerson>,
}

/// One exercise of a routine or a workout.
#[derive(Serialize, Deserialize)]
struct FileEntry<S> {
    /// A shipped exercise by its id, an own one as `own:` and its uid.
    exercise: String,
    /// Left out means the workout.
    #[serde(default, skip_serializing_if = "file::Part::is_workout")]
    part: file::Part,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    notes: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    swaps: Vec<String>,
    sets: Vec<S>,
}

#[derive(Default, Serialize, Deserialize)]
struct FileNumbers {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    weight_grams: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    reps: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    duration_s: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    distance_m: Option<i64>,
}

impl From<Values> for FileNumbers {
    fn from(v: Values) -> Self {
        FileNumbers {
            weight_grams: v.weight_grams,
            reps: v.reps,
            duration_s: v.duration_s,
            distance_m: v.distance_m,
        }
    }
}

impl FileNumbers {
    fn values(&self) -> Values {
        Values {
            weight_grams: self.weight_grams,
            reps: self.reps,
            duration_s: self.duration_s,
            distance_m: self.distance_m,
        }
    }
}

/// A planned set.
#[derive(Serialize, Deserialize)]
struct FileTarget {
    #[serde(rename = "type")]
    set_type: file::SetType,
    #[serde(flatten)]
    numbers: FileNumbers,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    reps_max: Option<i64>,
    rest_s: i64,
}

/// A done set.
#[derive(Serialize, Deserialize)]
struct FileSet {
    #[serde(rename = "type")]
    set_type: file::SetType,
    #[serde(flatten)]
    numbers: FileNumbers,
    rest_s: i64,
    done_ms: i64,
}

#[derive(Serialize, Deserialize)]
struct FileWeight {
    uid: String,
    grams: i64,
    at_ms: i64,
}

#[derive(Serialize, Deserialize)]
struct FileWeek {
    uid: String,
    name: String,
    /// Routine uids, Monday first; null is rest.
    days: Vec<Option<String>>,
    /// Only on the active week: the local date it is in use from.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    active_since: Option<String>,
}

#[derive(Serialize, Deserialize)]
struct FileDayChange {
    date: String,
    /// The routine's uid; left out for rest.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    routine: Option<String>,
    /// The uid of what the app itself put there, as on a date of a first week.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    app_routine: Option<String>,
}

/// Row number to uid.
fn uids(db: &Connection, table: &str) -> Result<HashMap<i64, String>> {
    let mut statement = db.prepare(&format!("SELECT id, uid FROM {table}"))?;
    let found = statement.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
    Ok(found.collect::<rusqlite::Result<_>>()?)
}

/// What the file calls each exercise, by its id here.
fn names(db: &Connection) -> Result<HashMap<String, String>> {
    let mut statement = db.prepare("SELECT id, uid, custom FROM exercises")?;
    let found = statement.query_map([], |r| {
        let (id, uid): (String, String) = (r.get(0)?, r.get(1)?);
        let name = if r.get(2)? {
            format!("{}{uid}", file::OWN)
        } else {
            id.clone()
        };
        Ok((id, name))
    })?;
    Ok(found.collect::<rusqlite::Result<_>>()?)
}

fn file_settings(
    settings: Settings,
    cleared: BTreeMap<String, i64>,
    names: &HashMap<String, String>,
) -> FileSettings {
    let steps = settings.weight_steps.iter();
    let weight_steps = steps
        .filter_map(|(id, &grams)| Some((names.get(id)?.clone(), grams)))
        .collect();
    let notes_cleared = cleared
        .into_iter()
        .filter_map(|(id, since)| Some((names.get(&id)?.clone(), since)))
        .collect();
    FileSettings {
        notes_cleared,
        weight_steps,
        ..settings.into()
    }
}

/// Visible ones, and hidden ones only where something in the file needs them.
fn own_exercises(
    db: &Connection,
    names: &HashMap<String, String>,
    used: &HashSet<String>,
) -> Result<Vec<FileExercise>> {
    let mut statement =
        db.prepare("SELECT id, uid, hidden FROM exercises WHERE custom = 1 ORDER BY n")?;
    let found = statement.query_map([], |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, String>(1)?,
            r.get::<_, bool>(2)?,
        ))
    })?;
    let mut list = Vec::new();
    for item in found {
        let (id, uid, hidden) = item?;
        if hidden && !used.contains(&names[&id]) {
            continue;
        }
        let exercise = catalog::get(db, &id)?;
        list.push(FileExercise {
            uid,
            name: exercise.name,
            kind: kind_to(exercise.kind),
            muscle: catalog::main_muscle(&exercise.muscles)
                .context("That exercise has no muscle")?
                .to_string(),
            // Only a shipped one can be named on another phone.
            movement: exercise
                .clip_id
                .filter(|clip| names.get(clip) == Some(clip)),
            hidden,
        });
    }
    Ok(list)
}

/// Names the exercise of an entry and its swaps, noting what was used.
fn entry<S>(
    names: &HashMap<String, String>,
    used: &mut HashSet<String>,
    exercise: &str,
    section: Section,
    notes: String,
    swaps: &[String],
    sets: Vec<S>,
) -> Result<FileEntry<S>> {
    let exercise = names
        .get(exercise)
        .context("That exercise does not exist")?
        .clone();
    let swaps: Vec<String> = swaps
        .iter()
        .filter_map(|id| names.get(id).cloned())
        .collect();
    used.extend(swaps.iter().chain([&exercise]).cloned());
    Ok(FileEntry {
        exercise,
        part: part_to(section),
        notes,
        swaps,
        sets,
    })
}

fn collect(db: &Connection, made_ms: i64) -> Result<Backup> {
    let names = names(db)?;
    let mut used = HashSet::new();

    let routine_uids = uids(db, "routines")?;
    let mut plans = Vec::new();
    for routine in routines::all(db)? {
        let mut exercises = Vec::new();
        for e in routine.exercises {
            let sets = e
                .sets
                .into_iter()
                .map(|s| FileTarget {
                    set_type: set_type_to(s.set_type),
                    numbers: s.target.into(),
                    reps_max: s.reps_max,
                    rest_s: s.rest_s,
                })
                .collect();
            exercises.push(entry(
                &names,
                &mut used,
                &e.exercise_id,
                e.section,
                e.notes,
                &e.alternatives,
                sets,
            )?);
        }
        plans.push(FileRoutine {
            uid: routine_uids[&routine.id].clone(),
            name: routine.name,
            exercises,
        });
    }

    let mut workouts = Vec::new();
    let mut statement = db.prepare(
        "SELECT id, uid FROM workouts WHERE ended_ms IS NOT NULL ORDER BY started_ms, id",
    )?;
    let found = statement.query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))?;
    for item in found {
        let (id, uid) = item?;
        let state = State::load(db, id)?;
        let mut exercises = Vec::new();
        for row in state.rows {
            let sets = row
                .sets
                .into_iter()
                .filter_map(|s| {
                    Some(FileSet {
                        set_type: set_type_to(s.set_type),
                        numbers: s.values.into(),
                        rest_s: s.rest_s,
                        done_ms: s.done_at_ms?,
                    })
                })
                .collect();
            exercises.push(entry(
                &names,
                &mut used,
                &row.exercise_id,
                row.section,
                row.notes,
                &row.alternatives,
                sets,
            )?);
        }
        let routine = state
            .routine_id
            .and_then(|id| routine_uids.get(&id).cloned());
        workouts.push(FileWorkout {
            uid,
            name: state.name,
            notes: state.notes,
            started_ms: state.started_ms,
            ended_ms: state.ended_ms.context("That workout is not finished")?,
            routine_deleted: state.routine_id.is_some() && routine.is_none(),
            routine,
            exercises,
            with: history::people_of(db, id)?,
        });
    }

    let mut statement =
        db.prepare("SELECT uid, grams, at_ms FROM body_weights ORDER BY at_ms, id")?;
    let body_weight = statement
        .query_map([], |r| {
            Ok(FileWeight {
                uid: r.get(0)?,
                grams: r.get(1)?,
                at_ms: r.get(2)?,
            })
        })?
        .collect::<rusqlite::Result<_>>()?;

    let mut found = Vec::new();
    let mut statement = db.prepare("SELECT uid, active_since FROM weeks WHERE id = ?1")?;
    for week in weeks::all(db)? {
        let (uid, active_since) = statement.query_row([week.id], |r| Ok((r.get(0)?, r.get(1)?)))?;
        let days = week.days.iter();
        found.push(FileWeek {
            uid,
            name: week.name,
            days: days
                .map(|id| id.and_then(|id| routine_uids.get(&id).cloned()))
                .collect(),
            active_since,
        });
    }
    let mut statement =
        db.prepare("SELECT date, routine_id, app_routine_id FROM day_changes ORDER BY date")?;
    let uid = |id: Option<i64>| id.and_then(|id| routine_uids.get(&id).cloned());
    let day_changes: Vec<FileDayChange> = statement
        .query_map([], |r| {
            Ok((
                r.get(0)?,
                r.get::<_, Option<i64>>(1)?,
                r.get::<_, Option<i64>>(2)?,
            ))
        })?
        .map(|row| {
            let (date, id, app) = row?;
            Ok(FileDayChange {
                date,
                routine: uid(id),
                app_routine: uid(app),
            })
        })
        .collect::<rusqlite::Result<_>>()?;

    // An app that only knows an older format would drop these without a word.
    let format = if workouts.iter().any(|w| !w.with.is_empty()) {
        FORMAT
    } else if found.is_empty() && day_changes.is_empty() {
        1
    } else {
        2
    };
    Ok(Backup {
        format,
        made_ms,
        settings: file_settings(settings::get(db)?, settings::notes_cleared(db)?, &names),
        exercises: own_exercises(db, &names, &used)?,
        routines: plans,
        workouts,
        body_weight,
        weeks: found,
        day_changes,
    })
}

fn sound(holds: bool) -> Result<()> {
    ensure!(holds, DAMAGED);
    Ok(())
}

/// Uids are 32 hexadecimal digits, each only once in its list.
fn check_uids<'a>(uids: impl Iterator<Item = &'a str>) -> Result<HashSet<&'a str>> {
    let mut seen = HashSet::new();
    for uid in uids {
        let hex = uid.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'));
        sound(uid.len() == 32 && hex && seen.insert(uid))?;
    }
    Ok(seen)
}

fn check_instant(ms: i64) -> Result<()> {
    sound((0..=LAST_MS).contains(&ms))
}

fn check_numbers(numbers: &FileNumbers, rest_s: i64) -> Result<()> {
    let n = numbers;
    let all = [n.weight_grams, n.reps, n.duration_s, n.distance_m];
    sound(rest_s >= 0 && all.iter().flatten().all(|&n| n >= 0))
}

/// The shipped exercises this app has.
fn shipped(db: &Connection) -> Result<HashSet<String>> {
    let mut statement = db.prepare("SELECT id FROM exercises WHERE custom = 0")?;
    let found = statement.query_map([], |r| r.get(0))?;
    Ok(found.collect::<rusqlite::Result<_>>()?)
}

/// Reads a file and checks every part of it.
fn read(db: &Connection, json: &str) -> Result<Backup> {
    ensure!(json.len() <= MAX_BYTES, "This backup is too large");
    let header: Header = serde_json::from_str(json).map_err(|_| anyhow!(NOT_A_BACKUP))?;
    ensure!(
        header.format <= FORMAT,
        "This backup needs a newer version of the app"
    );
    sound(header.format >= 1)?;
    let backup: Backup = serde_json::from_str(json).map_err(|_| anyhow!(DAMAGED))?;

    check_instant(backup.made_ms)?;
    sound(backup.settings.rest_s >= 0)?;
    let shipped = shipped(db)?;
    let unknown = |id: &str| anyhow!("This backup has an exercise this app does not know: {id}");

    let own = check_uids(backup.exercises.iter().map(|e| e.uid.as_str()))?;
    for exercise in &backup.exercises {
        sound(!exercise.name.trim().is_empty())?;
        sound(file::MUSCLES.contains(&exercise.muscle.as_str()))?;
        if let Some(movement) = &exercise.movement {
            ensure!(shipped.contains(movement), unknown(movement));
        }
    }
    let check_entry = |exercise: &String, swaps: &[String]| -> Result<()> {
        for id in swaps.iter().chain([exercise]) {
            let known = match id.strip_prefix(file::OWN) {
                Some(uid) => own.contains(uid),
                None => shipped.contains(id),
            };
            ensure!(known, unknown(id));
        }
        Ok(())
    };

    let routine_uids = check_uids(backup.routines.iter().map(|r| r.uid.as_str()))?;
    for routine in &backup.routines {
        sound(!routine.name.trim().is_empty())?;
        for e in &routine.exercises {
            check_entry(&e.exercise, &e.swaps)?;
            for set in &e.sets {
                check_numbers(&set.numbers, set.rest_s)?;
                sound(set.reps_max.is_none_or(|n| n >= 0))?;
            }
        }
    }

    check_uids(backup.workouts.iter().map(|w| w.uid.as_str()))?;
    for workout in &backup.workouts {
        sound(!workout.name.trim().is_empty())?;
        check_instant(workout.started_ms)?;
        check_instant(workout.ended_ms)?;
        sound(workout.ended_ms >= workout.started_ms)?;
        if let Some(uid) = &workout.routine {
            sound(routine_uids.contains(uid.as_str()))?;
        }
        let mut seen = HashSet::new();
        for one in &workout.with {
            let named = !one.account.is_empty() && !one.name.trim().is_empty();
            sound(named && seen.insert(one.account.as_str()))?;
        }
        for e in &workout.exercises {
            check_entry(&e.exercise, &e.swaps)?;
            for set in &e.sets {
                check_numbers(&set.numbers, set.rest_s)?;
                check_instant(set.done_ms)?;
            }
        }
    }

    check_uids(backup.body_weight.iter().map(|w| w.uid.as_str()))?;
    for weight in &backup.body_weight {
        body::check(weight.grams, weight.at_ms).context(DAMAGED)?;
    }
    check_uids(backup.weeks.iter().map(|w| w.uid.as_str()))?;
    for week in &backup.weeks {
        sound(!week.name.trim().is_empty() && week.days.len() == weeks::DAYS)?;
        for uid in week.days.iter().flatten() {
            sound(routine_uids.contains(uid.as_str()))?;
        }
        sound(week.active_since.as_deref().is_none_or(weeks::is_date))?;
    }
    let active = backup.weeks.iter().filter(|w| w.active_since.is_some());
    sound(active.count() <= 1)?;
    let mut dates = HashSet::new();
    for change in &backup.day_changes {
        sound(weeks::is_date(&change.date) && dates.insert(&change.date))?;
        for uid in change.routine.iter().chain(&change.app_routine) {
            sound(routine_uids.contains(uid.as_str()))?;
        }
    }
    Ok(backup)
}

fn set_uid(db: &Connection, table: &str, id: i64, uid: &str) -> Result<()> {
    db.prepare_cached(&format!("UPDATE {table} SET uid = ?1 WHERE id = ?2"))?
        .execute(params![uid, id])?;
    Ok(())
}

/// Replaces everything with what a checked file holds. Run it in a transaction.
fn replace(db: &Connection, backup: Backup) -> Result<()> {
    // Workouts before exercises: they refer to them.
    db.execute_batch(
        "DELETE FROM workouts; DELETE FROM weeks; DELETE FROM day_changes;
         DELETE FROM routines; DELETE FROM body_weights;
         DELETE FROM exercises WHERE custom = 1; DELETE FROM settings;",
    )?;

    // From the file's names back to ids here.
    let mut own = HashMap::new();
    for exercise in backup.exercises {
        let new = NewExercise {
            name: exercise.name,
            kind: kind_from(exercise.kind),
            muscle: exercise.muscle,
            clip_id: exercise.movement,
        };
        let id = catalog::create(db, new)?.id;
        db.execute(
            "UPDATE exercises SET uid = ?1, hidden = ?2 WHERE id = ?3",
            params![exercise.uid, exercise.hidden, id],
        )?;
        own.insert(format!("{}{}", file::OWN, exercise.uid), id);
    }
    let here = |name: String| own.get(&name).cloned().unwrap_or(name);

    // A step for an exercise that is not here is dropped: it is no reason to refuse the file.
    let shipped = shipped(db)?;
    let mut file = backup.settings;
    let cleared = std::mem::take(&mut file.notes_cleared)
        .into_iter()
        .filter(|(name, _)| own.contains_key(name) || shipped.contains(name))
        .map(|(name, since)| (here(name), since))
        .collect();
    let mut settings = Settings::from(file);
    settings.weight_steps = std::mem::take(&mut settings.weight_steps)
        .into_iter()
        .filter(|(name, grams)| *grams > 0 && (own.contains_key(name) || shipped.contains(name)))
        .map(|(name, grams)| (here(name), grams))
        .collect();
    settings::put(db, &settings)?;
    settings::set_notes_cleared(db, &cleared)?;

    let mut routine_ids = HashMap::new();
    for plan in backup.routines {
        let exercises = plan.exercises.into_iter().map(|e| RoutineExercise {
            exercise_id: here(e.exercise),
            section: part_from(e.part),
            notes: e.notes,
            alternatives: e.swaps.into_iter().map(here).collect(),
            sets: e
                .sets
                .into_iter()
                .map(|s| PlannedSet {
                    set_type: set_type_from(s.set_type),
                    target: s.numbers.values(),
                    reps_max: s.reps_max,
                    rest_s: s.rest_s,
                })
                .collect(),
        });
        let routine = Routine {
            id: 0,
            name: plan.name,
            exercises: exercises.collect(),
        };
        let id = routines::write(db, routine)?;
        set_uid(db, "routines", id, &plan.uid)?;
        routine_ids.insert(plan.uid, id);
    }

    for done in backup.workouts {
        let mut state = State::new(done.name, done.started_ms);
        state.notes = done.notes;
        state.ended_ms = Some(done.ended_ms);
        // Row ids start at 1, so 0 stands for a routine that is gone.
        state.routine_id = match done.routine {
            Some(uid) => routine_ids.get(&uid).copied(),
            None => done.routine_deleted.then_some(0),
        };
        for (slot, e) in done.exercises.into_iter().enumerate() {
            let sets: Vec<SetRow> = e
                .sets
                .into_iter()
                .map(|s| SetRow {
                    id: state.new_id(),
                    set_type: set_type_from(s.set_type),
                    values: s.numbers.values(),
                    rest_s: s.rest_s,
                    done_at_ms: Some(s.done_ms),
                    plan_set: None,
                })
                .collect();
            let exercise_id = here(e.exercise);
            let row = ExerciseRow {
                id: state.new_id(),
                slot: slot as i64,
                planned_exercise_id: exercise_id.clone(),
                exercise_id,
                plan_index: None,
                notes: e.notes,
                alternatives: e.swaps.into_iter().map(here).collect(),
                section: part_from(e.part),
                // Only the mark of an untrained workout part has no sets.
                skipped: sets.is_empty() && e.part.is_workout(),
                sets,
            };
            state.rows.push(row);
        }
        state.save(db)?;
        set_uid(db, "workouts", state.id, &done.uid)?;
        for one in done.with {
            db.prepare_cached(
                "INSERT INTO workout_people (workout_id, account_id, name) VALUES (?1, ?2, ?3)",
            )?
            .execute(params![state.id, one.account, one.name])?;
        }
    }

    for week in backup.weeks {
        let new = Week {
            id: 0,
            name: week.name,
            days: week
                .days
                .iter()
                .map(|uid| uid.as_ref().and_then(|uid| routine_ids.get(uid).copied()))
                .collect(),
            active: false,
        };
        let id = weeks::write(db, &new)?;
        set_uid(db, "weeks", id, &week.uid)?;
        db.execute(
            "UPDATE weeks SET active_since = ?1 WHERE id = ?2",
            params![week.active_since, id],
        )?;
    }
    for change in backup.day_changes {
        let id = |uid: Option<String>| uid.and_then(|uid| routine_ids.get(&uid).copied());
        db.execute(
            "INSERT INTO day_changes (date, routine_id, app_routine_id) VALUES (?1, ?2, ?3)",
            params![change.date, id(change.routine), id(change.app_routine)],
        )?;
    }

    let mut insert =
        db.prepare("INSERT INTO body_weights (uid, grams, at_ms) VALUES (?1, ?2, ?3)")?;
    for weight in backup.body_weight {
        insert.execute(params![weight.uid, weight.grams, weight.at_ms])?;
    }
    Ok(())
}

/// Quoted, and with a leading apostrophe where a spreadsheet would run it as a formula.
fn cell(text: &str) -> String {
    let formula = text.starts_with(['=', '+', '-', '@', '\t', '\r', '\n', '＝', '＋', '－', '＠']);
    let guard = if formula { "'" } else { "" };
    format!("\"{guard}{}\"", text.replace('"', "\"\""))
}

fn kilograms(grams: i64) -> String {
    match grams % 1000 {
        0 => (grams / 1000).to_string(),
        rest => format!("{}.{rest:03}", grams / 1000)
            .trim_end_matches('0')
            .to_string(),
    }
}

impl Store {
    /// Everything the person has, except a running workout.
    pub fn write_backup(&self, now_ms: i64) -> Result<String> {
        let json = serde_json::to_string(&collect(&self.db, now_ms)?)?;
        // Better to hear it now than when the old phone is gone.
        read(&self.db, &json).context("This backup could not be restored, so it was not made")?;
        Ok(json)
    }

    pub fn look_at_backup(&self, json: &str) -> Result<BackupSummary> {
        let backup = read(&self.db, json)?;
        let starts = || backup.workouts.iter().map(|w| w.started_ms);
        Ok(BackupSummary {
            made_ms: backup.made_ms,
            exercises: backup.exercises.iter().filter(|e| !e.hidden).count() as i64,
            routines: backup.routines.len() as i64,
            workouts: backup.workouts.len() as i64,
            body_weights: backup.body_weight.len() as i64,
            weeks: backup.weeks.len() as i64,
            first_workout_ms: starts().min(),
            last_workout_ms: starts().max(),
        })
    }

    /// Replaces everything, or changes nothing.
    pub fn restore_backup(&mut self, json: &str) -> Result<()> {
        let tx = self.db.transaction()?;
        ensure!(
            State::active_id(&tx)?.is_none(),
            "A workout is running. Finish or discard it first"
        );
        let backup = read(&tx, json)?;
        replace(&tx, backup)?;
        tx.commit()?;
        Ok(())
    }

    /// One row for each done set of the finished workouts, oldest first, in metric units.
    pub fn write_csv(&self) -> Result<String> {
        // The mark at the start tells spreadsheets the text is UTF-8.
        let mut csv = String::from(
            "\u{feff}started_utc,workout,exercise,set,set_type,weight_kg,reps,duration_s,\
             distance_m,rest_s,exercise_notes,workout_notes,part\r\n",
        );
        let mut statement = self.db.prepare(
            "SELECT ifnull(strftime('%Y-%m-%d %H:%M:%S', w.started_ms / 1000, 'unixepoch'), ''),
                 w.name, x.name, e.id, s.set_type, s.weight_grams, s.reps, s.duration_s,
                 s.distance_m, s.rest_s, e.notes, w.notes, e.section
             FROM workouts w
             CROSS JOIN workout_exercises e ON e.workout_id = w.id
             CROSS JOIN workout_sets s ON s.workout_exercise_id = e.id
             CROSS JOIN exercises x ON x.id = e.exercise_id
             WHERE w.ended_ms IS NOT NULL AND s.done_at_ms IS NOT NULL
             ORDER BY w.started_ms, w.id, e.position, s.position",
        )?;
        let mut rows = statement.query([])?;
        let (mut row_id, mut number) = (0, 0);
        while let Some(r) = rows.next()? {
            let exercise_row: i64 = r.get(3)?;
            number = if exercise_row == row_id {
                number + 1
            } else {
                1
            };
            row_id = exercise_row;
            let text = |i| -> Result<String> { Ok(cell(&r.get::<_, String>(i)?)) };
            let count = |i| -> Result<String> {
                Ok(r.get::<_, Option<i64>>(i)?
                    .map_or_else(String::new, |n| n.to_string()))
            };
            let set_type = match from_json(&r.get::<_, String>(4)?)? {
                SetType::Normal => "normal",
                SetType::WarmUp => "warm-up",
                SetType::Drop => "drop",
                SetType::Failure => "failure",
            };
            let line = [
                text(0)?,
                text(1)?,
                text(2)?,
                number.to_string(),
                set_type.to_string(),
                r.get::<_, Option<i64>>(5)?
                    .map_or_else(String::new, kilograms),
                count(6)?,
                count(7)?,
                count(8)?,
                count(9)?,
                text(10)?,
                text(11)?,
                match from_json(&r.get::<_, String>(12)?)? {
                    Section::WarmUp => "warm-up",
                    Section::Workout => "workout",
                    Section::Stretch => "stretch",
                }
                .to_string(),
            ];
            csv.push_str(&line.join(","));
            csv.push_str("\r\n");
        }
        Ok(csv)
    }
}
