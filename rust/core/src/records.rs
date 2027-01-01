//! Records and progress. Nothing here is stored: it is all worked out from the done sets, so
//! changing or deleting a workout corrects it. Warm-ups never count.
use std::collections::HashMap;

use rusqlite::{params, Connection};

use crate::{
    catalog, DoneExercise, ExerciseRecord, Kind, MuscleSets, ProgressPoint, RecordKind, Result,
    Section, SetType, Store, Values, WorkoutExercise,
};

/// How a warm-up set is written in the file.
pub(crate) const WARM_UP: &str = "\"WarmUp\"";
/// How the workout part is written there; only it counts.
pub(crate) const WORKOUT: &str = "\"Workout\"";

pub(crate) fn records_of(kind: Kind) -> &'static [RecordKind] {
    use RecordKind::*;
    match kind {
        Kind::WeightReps => &[HeaviestWeight, OneRepMax, SetVolume],
        Kind::BodyweightReps => &[MostReps],
        Kind::BodyweightAdded => &[HeaviestWeight, MostReps],
        Kind::BodyweightAssisted => &[LeastAssistance, MostReps],
        Kind::Duration => &[LongestDuration],
        Kind::DistanceDuration => &[LongestDistance, LongestDuration],
    }
}

/// Epley, in whole grams. Above 12 reps it says too little to be worth showing.
fn one_rep_max(weight: i64, reps: i64) -> Option<i64> {
    match reps {
        1 => Some(weight),
        2..=12 => Some(weight.saturating_mul(30 + reps).saturating_add(15) / 30),
        _ => None,
    }
}

/// What a done set achieved of one kind, if it says anything about it.
pub(crate) fn measure(record: RecordKind, kind: Kind, v: &Values) -> Option<i64> {
    let some = |n: Option<i64>| n.filter(|&n| n > 0);
    match record {
        // With added weight, none means nothing was added, which the first plate beats.
        RecordKind::HeaviestWeight if kind == Kind::BodyweightAdded => {
            Some(v.weight_grams.unwrap_or(0))
        }
        RecordKind::HeaviestWeight => some(v.weight_grams),
        RecordKind::OneRepMax => one_rep_max(some(v.weight_grams)?, v.reps?),
        RecordKind::SetVolume => some(Some(v.weight_grams?.saturating_mul(v.reps?))),
        RecordKind::MostReps => some(v.reps),
        // No number is unknown, not zero help.
        RecordKind::LeastAssistance => v.weight_grams,
        RecordKind::LongestDuration => some(v.duration_s),
        RecordKind::LongestDistance => some(v.distance_m),
    }
}

/// Equal is not better.
pub(crate) fn beats(record: RecordKind, new: i64, old: i64) -> bool {
    match record {
        RecordKind::LeastAssistance => new < old,
        _ => new > old,
    }
}

pub(crate) fn better(record: RecordKind, best: Option<i64>, new: Option<i64>) -> Option<i64> {
    match (best, new) {
        (Some(old), Some(new)) => Some(if beats(record, new, old) { new } else { old }),
        _ => best.or(new),
    }
}

struct Done {
    workout_id: i64,
    started_ms: i64,
    values: Values,
}

/// Every done set of an exercise in finished workouts started from `from_ms` and before `before`
/// in the order of `(started_ms, id)`, oldest first.
fn done_sets(
    db: &Connection,
    exercise_id: &str,
    from_ms: i64,
    before: (i64, i64),
) -> Result<Vec<Done>> {
    // CROSS JOIN fixes the order, so it starts from the exercise's own index.
    let mut statement = db.prepare_cached(
        "SELECT w.id, w.started_ms, s.weight_grams, s.reps, s.duration_s, s.distance_m
         FROM workout_exercises e
         CROSS JOIN workouts w ON w.id = e.workout_id
         CROSS JOIN workout_sets s ON s.workout_exercise_id = e.id
         WHERE e.exercise_id = ?1 AND w.ended_ms IS NOT NULL AND w.started_ms >= ?2
             AND (w.started_ms, w.id) < (?3, ?4)
             AND s.done_at_ms IS NOT NULL AND s.set_type <> ?5 AND e.section = ?6
         ORDER BY w.started_ms, w.id, s.done_at_ms, e.position, s.position",
    )?;
    let found = statement.query_map(
        params![exercise_id, from_ms, before.0, before.1, WARM_UP, WORKOUT],
        |r| {
            Ok(Done {
                workout_id: r.get(0)?,
                started_ms: r.get(1)?,
                values: Values {
                    weight_grams: r.get(2)?,
                    reps: r.get(3)?,
                    duration_s: r.get(4)?,
                    distance_m: r.get(5)?,
                },
            })
        },
    )?;
    Ok(found.collect::<rusqlite::Result<_>>()?)
}

/// Fills in what each done set beat at that moment: the earlier workouts, and the sets of this one
/// done before it. History is read once for each exercise, and only where something is done.
pub(crate) fn mark(
    db: &Connection,
    workout_id: i64,
    started_ms: i64,
    exercises: &mut [WorkoutExercise],
) -> Result<()> {
    let mut done: HashMap<String, Vec<(i64, usize, usize)>> = HashMap::new();
    for (e, exercise) in exercises.iter().enumerate() {
        if exercise.section != Section::Workout {
            continue;
        }
        for (s, set) in exercise.sets.iter().enumerate() {
            if let Some(at) = set.done_at_ms.filter(|_| set.set_type != SetType::WarmUp) {
                let list = done.entry(exercise.exercise.id.clone()).or_default();
                list.push((at, e, s));
            }
        }
    }
    for (id, mut sets) in done {
        let history = done_sets(db, &id, i64::MIN, (started_ms, workout_id))?;
        // The first time with an exercise is a start.
        if history.is_empty() {
            continue;
        }
        sets.sort_unstable();
        let kind = exercises[sets[0].1].exercise.kind;
        for &record in records_of(kind) {
            let mut best = history.iter().fold(None, |best, set| {
                better(record, best, measure(record, kind, &set.values))
            });
            for &(_, e, s) in &sets {
                let set = &mut exercises[e].sets[s];
                let new = measure(record, kind, &set.values);
                if best
                    .zip(new)
                    .is_some_and(|(old, new)| beats(record, new, old))
                {
                    set.records.push(record);
                }
                best = better(record, best, new);
            }
        }
    }
    Ok(())
}

impl Store {
    /// The best of each kind over all finished workouts, held by the one that did it first.
    pub fn exercise_records(&self, id: &str) -> Result<Vec<ExerciseRecord>> {
        let kind = catalog::get(&self.db, id)?.kind;
        let history = done_sets(&self.db, id, i64::MIN, (i64::MAX, i64::MAX))?;
        let best = |&record: &RecordKind| {
            let mut best: Option<ExerciseRecord> = None;
            for set in &history {
                let Some(value) = measure(record, kind, &set.values) else {
                    continue;
                };
                // Of the same weight, the set with the most times, as every sentence says it.
                let of_weight = matches!(
                    record,
                    RecordKind::HeaviestWeight | RecordKind::LeastAssistance
                );
                if best.as_ref().is_none_or(|b| {
                    beats(record, value, b.value)
                        || (of_weight && value == b.value && set.values.reps > b.set.reps)
                }) {
                    best = Some(ExerciseRecord {
                        kind: record,
                        value,
                        workout_id: set.workout_id,
                        started_ms: set.started_ms,
                        set: set.values.clone(),
                    });
                }
            }
            best
        };
        Ok(records_of(kind).iter().filter_map(best).collect())
    }

    /// For each number of times done with a weight, the most weight (or the least help), held by the
    /// one that did it first. Fewest times first.
    pub fn records_by_times(&self, id: &str) -> Result<Vec<ExerciseRecord>> {
        let kind = catalog::get(&self.db, id)?.kind;
        let weighed = [RecordKind::HeaviestWeight, RecordKind::LeastAssistance];
        let Some(&record) = records_of(kind).iter().find(|r| weighed.contains(r)) else {
            return Ok(Vec::new());
        };
        let mut best = std::collections::BTreeMap::<i64, ExerciseRecord>::new();
        for set in done_sets(&self.db, id, i64::MIN, (i64::MAX, i64::MAX))? {
            let (Some(reps), Some(value)) = (set.values.reps, measure(record, kind, &set.values))
            else {
                continue;
            };
            // No added weight is no best.
            if value == 0 || reps == 0 {
                continue;
            }
            if best
                .get(&reps)
                .is_none_or(|b| beats(record, value, b.value))
            {
                best.insert(
                    reps,
                    ExerciseRecord {
                        kind: record,
                        value,
                        workout_id: set.workout_id,
                        started_ms: set.started_ms,
                        set: set.values,
                    },
                );
            }
        }
        Ok(best.into_values().collect())
    }

    /// One point for each finished workout with this exercise since `from_ms`, oldest first.
    pub fn exercise_progress(&self, id: &str, from_ms: i64) -> Result<Vec<ProgressPoint>> {
        let kind = catalog::get(&self.db, id)?.kind;
        let history = done_sets(&self.db, id, from_ms, (i64::MAX, i64::MAX))?;
        let has = |record| records_of(kind).contains(&record);
        let points = history
            .chunk_by(|a, b| a.workout_id == b.workout_id)
            .map(|sets| {
                let measured = |record| {
                    sets.iter()
                        .filter_map(move |s| measure(record, kind, &s.values))
                };
                let best = |record| {
                    measured(record)
                        .fold(None, |best, new| better(record, best, Some(new)))
                        .filter(|_| has(record))
                };
                let most = |field: fn(&Values) -> Option<i64>| {
                    sets.iter().filter_map(|s| field(&s.values)).max()
                };
                let volume = measured(RecordKind::SetVolume).reduce(i64::saturating_add);
                let weight =
                    best(RecordKind::HeaviestWeight).or_else(|| best(RecordKind::LeastAssistance));
                ProgressPoint {
                    weight_reps: weight.and_then(|w| {
                        let at = sets.iter().filter(|s| {
                            let v = s.values.weight_grams;
                            v.or((kind == Kind::BodyweightAdded).then_some(0)) == Some(w)
                        });
                        at.filter_map(|s| s.values.reps).max()
                    }),
                    workout_id: sets[0].workout_id,
                    started_ms: sets[0].started_ms,
                    weight_grams: weight,
                    one_rep_max_grams: best(RecordKind::OneRepMax),
                    volume: volume.filter(|_| has(RecordKind::SetVolume)),
                    reps: most(|v| v.reps).filter(|_| !kind.is_timed()),
                    duration_s: most(|v| v.duration_s).filter(|_| kind.is_timed()),
                    distance_m: most(|v| v.distance_m).filter(|_| kind == Kind::DistanceDuration),
                }
            });
        Ok(points.collect())
    }

    /// The exercises done in most finished workouts since `from_ms`; of equals, the latest first.
    pub fn most_done(&self, from_ms: i64, limit: i64) -> Result<Vec<DoneExercise>> {
        let mut statement = self.db.prepare(
            "SELECT e.exercise_id, count(DISTINCT w.id) AS times, max(w.started_ms) AS latest
             FROM workouts w CROSS JOIN workout_exercises e ON e.workout_id = w.id
             WHERE w.ended_ms IS NOT NULL AND w.started_ms >= ?1 AND EXISTS (
                 SELECT 1 FROM workout_sets s WHERE s.workout_exercise_id = e.id
                     AND s.done_at_ms IS NOT NULL AND s.set_type <> ?2 AND e.section = ?4)
             GROUP BY e.exercise_id ORDER BY times DESC, latest DESC, e.exercise_id LIMIT ?3",
        )?;
        let found = statement.query_map(params![from_ms, WARM_UP, limit.max(0), WORKOUT], |r| {
            Ok((r.get::<_, String>(0)?, r.get(1)?))
        })?;
        found
            .map(|item| {
                let (id, workouts) = item?;
                Ok(DoneExercise {
                    exercise: catalog::get(&self.db, &id)?,
                    workouts,
                })
            })
            .collect()
    }

    /// Done sets of finished workouts started in `[from_ms, to_ms)`, counted for the main muscle
    /// of each exercise. Only what [`catalog::is_strength`] counts. Most first.
    pub fn muscle_sets(&self, from_ms: i64, to_ms: i64) -> Result<Vec<MuscleSets>> {
        let mut statement = self.db.prepare(
            "SELECT e.exercise_id, count(*)
             FROM workouts w
             CROSS JOIN workout_exercises e ON e.workout_id = w.id
             CROSS JOIN workout_sets s ON s.workout_exercise_id = e.id
             WHERE w.ended_ms IS NOT NULL AND w.started_ms >= ?1 AND w.started_ms < ?2
                 AND s.done_at_ms IS NOT NULL AND s.set_type <> ?3 AND e.section = ?4
             GROUP BY e.exercise_id",
        )?;
        let found = statement.query_map(params![from_ms, to_ms, WARM_UP, WORKOUT], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?))
        })?;
        let mut counts: HashMap<String, i64> = HashMap::new();
        for item in found {
            let (id, sets) = item?;
            let exercise = catalog::get(&self.db, &id)?;
            if !catalog::is_strength(&exercise.id, exercise.kind) {
                continue;
            }
            if let Some(muscle) = catalog::main_muscle(&exercise.muscles) {
                *counts.entry(muscle.to_string()).or_default() += sets;
            }
        }
        let mut list: Vec<MuscleSets> = counts
            .into_iter()
            .map(|(muscle, sets)| MuscleSets {
                group: catalog::group_of(&muscle).unwrap_or(&muscle).to_string(),
                muscle,
                sets,
            })
            .collect();
        list.sort_by(|a, b| b.sets.cmp(&a.sets).then_with(|| a.muscle.cmp(&b.muscle)));
        Ok(list)
    }
}
