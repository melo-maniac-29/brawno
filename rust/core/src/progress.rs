//! What a person's own training says back to them. Nothing here is stored: it is all worked out
//! from finished workouts. Warm-ups never count.
use std::collections::BTreeMap;

use anyhow::ensure;
use rusqlite::{params, OptionalExtension};

use crate::offer;
use crate::records::{beats, measure, records_of, WARM_UP, WORKOUT};
use crate::weeks::{self, TRAINED};
use crate::{
    catalog, history, routines, settings, DayBest, ExerciseSets, Going, GroupSets, Kind, LastSame,
    RecordKind, Result, RowRest, Section, StepUp, Store, Stuck, Totals, Values,
};

const DAY: i64 = 86_400_000;

/// How many weeks [`Going`] shows.
const SHOWN_WEEKS: usize = 12;

/// Done sets that are not warm-ups, of the workout part, of the workout `?1`.
const SETS_OF: &str = "SELECT count(*) FROM workout_exercises e
    JOIN workout_sets s ON s.workout_exercise_id = e.id
    WHERE e.workout_id = ?1 AND s.done_at_ms IS NOT NULL
        AND s.set_type <> '\"WarmUp\"' AND e.section = '\"Workout\"'";

/// Which best is said where one workout set several of an exercise.
const TELLING: [RecordKind; 7] = [
    RecordKind::HeaviestWeight,
    RecordKind::LeastAssistance,
    RecordKind::MostReps,
    RecordKind::LongestDistance,
    RecordKind::LongestDuration,
    RecordKind::OneRepMax,
    RecordKind::SetVolume,
];

fn median(mut seconds: Vec<i64>) -> Option<i64> {
    seconds.sort_unstable();
    let middle = seconds.get(seconds.len() / 2)?;
    // To five seconds: a clock set to 2:33 would claim to know too much.
    Some((middle + 2) / 5 * 5)
}

/// Pauses longer than this were not rests.
const LONGEST_REST_MS: i64 = 600_000;

impl Store {
    /// The same routine's latest finished workout before this one. None where there is none, or
    /// where this workout came from no routine.
    pub fn same_as_last(&self, id: i64) -> Result<Option<LastSame>> {
        let last: Option<(i64, i64)> = self
            .db
            .query_row(
                &format!(
                    "SELECT workouts.id, workouts.started_ms FROM workouts, workouts AS now
                     WHERE now.id = ?1 AND workouts.routine_id = now.routine_id
                         AND workouts.ended_ms IS NOT NULL
                         AND (workouts.started_ms, workouts.id) < (now.started_ms, now.id)
                         AND {TRAINED}
                     ORDER BY workouts.started_ms DESC, workouts.id DESC LIMIT 1"
                ),
                [id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        let Some((before, started_ms)) = last else {
            return Ok(None);
        };
        let count = |id: i64| self.db.query_row(SETS_OF, [id], |r| r.get(0));
        Ok(Some(LastSame {
            started_ms,
            sets: count(before)?,
            sets_now: count(id)?,
        }))
    }

    /// `week_starts_ms` are the local starts of weeks, this week first, as `weeks_in_a_row` takes.
    pub fn going(&self, week_starts_ms: Vec<i64>) -> Result<Going> {
        let (workouts, first): (u32, Option<i64>) = self.db.query_row(
            &format!(
                "SELECT count(*), min(started_ms) FROM workouts
                 WHERE ended_ms IS NOT NULL AND {TRAINED}"
            ),
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        let in_a_row = self.weeks_in_a_row(week_starts_ms.clone())?;
        let mut weeks = Vec::new();
        if let Some(first) = first {
            let mut count = self.db.prepare(&format!(
                "SELECT count(*) FROM workouts
                 WHERE ended_ms IS NOT NULL AND started_ms >= ?1 AND started_ms < ?2 AND {TRAINED}"
            ))?;
            let mut end = i64::MAX;
            for &start in week_starts_ms.iter().take(SHOWN_WEEKS) {
                weeks.push(count.query_row([start, end], |r| r.get(0))?);
                if start <= first {
                    break;
                }
                end = start;
            }
            weeks.reverse();
        }
        Ok(Going {
            workouts,
            weeks,
            in_a_row,
        })
    }

    /// Workouts, sets and minutes of those started in `[from_ms, to_ms)`.
    pub fn totals(&self, from_ms: i64, to_ms: i64) -> Result<Totals> {
        let found = "FROM workouts WHERE ended_ms IS NOT NULL AND started_ms >= ?1
             AND started_ms < ?2";
        let (workouts, minutes) = self.db.query_row(
            // A clock set back during a workout makes no time less than none.
            &format!(
                "SELECT count(*), ifnull(sum(max(ended_ms - started_ms, 0) / 60000), 0)
                 {found} AND {TRAINED}"
            ),
            [from_ms, to_ms],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        let sets = self.db.query_row(
            "SELECT count(*) FROM workouts w
             CROSS JOIN workout_exercises e ON e.workout_id = w.id
             CROSS JOIN workout_sets s ON s.workout_exercise_id = e.id
             WHERE w.ended_ms IS NOT NULL AND w.started_ms >= ?1 AND w.started_ms < ?2
                 AND s.done_at_ms IS NOT NULL AND s.set_type <> ?3 AND e.section = ?4",
            params![from_ms, to_ms, WARM_UP, WORKOUT],
            |r| r.get(0),
        )?;
        Ok(Totals {
            workouts,
            sets,
            minutes,
        })
    }

    /// The sets the week in use plans for each part of the body, by name; none without a week in
    /// use. Takes what `week_view` takes.
    pub fn planned_sets(
        &self,
        day_starts_ms: Vec<i64>,
        dates: Vec<String>,
        today: u8,
    ) -> Result<Vec<GroupSets>> {
        if !self.weeks()?.iter().any(|w| w.active) {
            return Ok(Vec::new());
        }
        let days = self.week_view(day_starts_ms, dates, today)?;
        let (planned, _) = weeks::plan_of(&self.db, &days)?;
        Ok(planned
            .into_iter()
            .map(|(group, sets)| GroupSets {
                group: group.to_string(),
                sets,
            })
            .collect())
    }

    /// Done sets of finished workouts started in `[from_ms, to_ms)` by exercise, most first. What
    /// [`Store::muscle_sets`] counts, with the exercises that did it.
    pub fn exercise_sets(&self, from_ms: i64, to_ms: i64) -> Result<Vec<ExerciseSets>> {
        let mut statement = self.db.prepare(
            "SELECT e.exercise_id, count(*) AS sets
             FROM workouts w
             CROSS JOIN workout_exercises e ON e.workout_id = w.id
             CROSS JOIN workout_sets s ON s.workout_exercise_id = e.id
             WHERE w.ended_ms IS NOT NULL AND w.started_ms >= ?1 AND w.started_ms < ?2
                 AND s.done_at_ms IS NOT NULL AND s.set_type <> ?3 AND e.section = ?4
             GROUP BY e.exercise_id ORDER BY sets DESC, e.exercise_id",
        )?;
        let found = statement.query_map(params![from_ms, to_ms, WARM_UP, WORKOUT], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?))
        })?;
        let mut list = Vec::new();
        for item in found {
            let (id, sets) = item?;
            let exercise = catalog::get(&self.db, &id)?;
            if !catalog::is_strength(&exercise.id, exercise.kind) {
                continue;
            }
            if let Some(muscle) = catalog::main_muscle(&exercise.muscles) {
                list.push(ExerciseSets {
                    group: catalog::group_of(muscle).unwrap_or(muscle).to_string(),
                    muscle: muscle.to_string(),
                    exercise_id: id,
                    name: exercise.name,
                    sets,
                });
            }
        }
        Ok(list)
    }

    /// The bests set in workouts started in `[from_ms, to_ms)`, newest first. One pass over every
    /// done set, since a best is one only against all that came before.
    pub fn bests(&self, from_ms: i64, to_ms: i64) -> Result<Vec<DayBest>> {
        let mut statement = self.db.prepare(
            "SELECT e.exercise_id, w.id, w.started_ms,
                    s.weight_grams, s.reps, s.duration_s, s.distance_m
             FROM workouts w
             CROSS JOIN workout_exercises e ON e.workout_id = w.id
             CROSS JOIN workout_sets s ON s.workout_exercise_id = e.id
             WHERE w.ended_ms IS NOT NULL AND w.started_ms < ?1
                 AND s.done_at_ms IS NOT NULL AND s.set_type <> ?2 AND e.section = ?3
             ORDER BY e.exercise_id, w.started_ms, w.id, s.done_at_ms, e.position, s.position",
        )?;
        let mut rows = statement.query(params![to_ms, WARM_UP, WORKOUT])?;
        let mut sets: Vec<(String, i64, i64, Values)> = Vec::new();
        while let Some(r) = rows.next()? {
            let values = Values {
                weight_grams: r.get(3)?,
                reps: r.get(4)?,
                duration_s: r.get(5)?,
                distance_m: r.get(6)?,
            };
            sets.push((r.get(0)?, r.get(1)?, r.get(2)?, values));
        }
        let mut found = Vec::new();
        for of_one in sets.chunk_by(|a, b| a.0 == b.0) {
            let exercise = catalog::get(&self.db, &of_one[0].0)?;
            let kind = exercise.kind;
            let records = records_of(kind);
            let mut best = vec![None::<i64>; records.len()];
            for (i, session) in of_one.chunk_by(|a, b| a.1 == b.1).enumerate() {
                // The most telling of what this workout beat, with the set that did it.
                let mut said: Option<(usize, RecordKind, i64, &Values)> = None;
                for (&record, best) in records.iter().zip(&mut best) {
                    let mut top: Option<(i64, &Values)> = None;
                    for (.., values) in session {
                        let Some(value) = measure(record, kind, values) else {
                            continue;
                        };
                        if top.is_none_or(|(old, _)| beats(record, value, old)) {
                            top = Some((value, values));
                        }
                    }
                    let Some((value, values)) = top else {
                        continue;
                    };
                    let beat = best.is_some_and(|old| beats(record, value, old));
                    if beat || best.is_none() {
                        *best = Some(value);
                    }
                    let rank = TELLING.iter().position(|&t| t == record).unwrap_or(0);
                    if i > 0 && beat && said.is_none_or(|s| rank < s.0) {
                        said = Some((rank, record, value, values));
                    }
                }
                let (_, workout_id, started_ms, _) = session[0];
                if let Some((_, kind, value, set)) = said.filter(|_| started_ms >= from_ms) {
                    found.push(DayBest {
                        exercise: exercise.clone(),
                        group: catalog::main_muscle(&exercise.muscles)
                            .and_then(catalog::group_of)
                            .unwrap_or_default()
                            .to_string(),
                        workout_id,
                        started_ms,
                        kind,
                        value,
                        set: set.clone(),
                    });
                }
            }
        }
        found.sort_by(|a, b| {
            (b.started_ms, b.workout_id, &a.exercise.name).cmp(&(
                a.started_ms,
                a.workout_id,
                &b.exercise.name,
            ))
        });
        Ok(found)
    }

    /// Whether the best set of an exercise has not moved: done at least eight times, and the latest
    /// four or more of them over three weeks or more at one weight, none with more than the first
    /// of those. A lighter day is not stored, so a lighter weight ends the stretch. None where it
    /// was not done in the four weeks before `now_ms`.
    pub fn stuck(&self, exercise_id: &str, now_ms: i64) -> Result<Option<Stuck>> {
        let kind = catalog::get(&self.db, exercise_id)?.kind;
        let history = history::sessions(
            &self.db,
            exercise_id,
            (i64::MAX, i64::MAX),
            i64::MAX,
            Some(true),
        )?;
        // The best set of each workout, as weight (with help, less is more) and what was done.
        let rank = |v: &Values| {
            let weight = v.weight_grams.unwrap_or(0);
            let weight = if kind == Kind::BodyweightAssisted {
                -weight
            } else {
                weight
            };
            (weight, v.reps, v.duration_s, v.distance_m)
        };
        let bests: Vec<(i64, Values)> = history
            .into_iter()
            .filter_map(|session| {
                let working = session.sets.into_iter().zip(session.set_types);
                let best = working
                    .filter(|(_, t)| *t != crate::SetType::WarmUp)
                    .map(|(v, _)| v)
                    .max_by_key(&rank)?;
                Some((session.started_ms, best))
            })
            .collect();
        // Newest first.
        let Some((latest, _)) = bests.first() else {
            return Ok(None);
        };
        if bests.len() < 8 || now_ms - latest > 28 * DAY {
            return Ok(None);
        }
        // The longest stretch back from the latest in which the first was never beaten.
        let mut anchor = 0;
        let mut most = rank(&bests[0].1);
        for (i, (_, set)) in bests.iter().enumerate() {
            let mine = rank(set);
            if mine.0 != most.0 {
                break;
            }
            let none_better = most.1 <= mine.1 && most.2 <= mine.2 && most.3 <= mine.3;
            if none_better {
                anchor = i;
            }
            most = (
                mine.0,
                most.1.max(mine.1),
                most.2.max(mine.2),
                most.3.max(mine.3),
            );
        }
        let (since_ms, set) = bests[anchor].clone();
        // Two hours short of three weeks is three weeks: the clocks change.
        if anchor < 3 || latest - since_ms < 21 * DAY - DAY / 12 {
            return Ok(None);
        }
        let saved = settings::get(&self.db)?;
        let chosen = saved.weight_steps.get(exercise_id);
        let smaller_step_grams = set
            .weight_grams
            .filter(|&w| w > 0 && chosen.is_none() && kind == Kind::WeightReps)
            .and_then(|weight| {
                let usual = offer::stepped_weight(weight, saved.pounds, None, true);
                let (unit, small) = if saved.pounds {
                    (453.592_37, 2.5)
                } else {
                    (1000.0, 1.0)
                };
                // On what can be loaded: a weight typed in the other unit is not a round one.
                let grain = if saved.pounds { 2.5 } else { 0.5 };
                let next = ((weight as f64 / unit + small) / grain).round() * grain;
                let next = (next * unit).round() as i64;
                (next > weight && next < usual).then_some(next)
            });
        Ok(Some(Stuck {
            since_ms,
            weeks: (latest - since_ms + DAY / 2) / (7 * DAY),
            set,
            smaller_step_grams,
        }))
    }

    /// The weight to try next time, where every working set of last time reached the top of the
    /// range its routine asks for.
    pub fn next_weight(&self, exercise_id: &str) -> Result<Option<i64>> {
        let step = self.next_step(exercise_id)?;
        Ok(step.map(|s| s.last_weight_grams + s.step_grams))
    }

    /// The same with what it comes from: the weight and the times of last time, and the step.
    pub fn next_step(&self, exercise_id: &str) -> Result<Option<StepUp>> {
        let routine: Option<i64> = self
            .db
            .query_row(
                "SELECT w.routine_id FROM workout_exercises e JOIN workouts w ON w.id = e.workout_id
                 WHERE e.exercise_id = ?1 AND w.ended_ms IS NOT NULL AND e.section = ?2
                 ORDER BY w.started_ms DESC, w.id DESC LIMIT 1",
                params![exercise_id, WORKOUT],
                |r| r.get(0),
            )
            .optional()?
            .flatten();
        let Some(routine) = routine else {
            return Ok(None);
        };
        let Some(routine) = routines::find(&self.db, routine)? else {
            return Ok(None);
        };
        let planned: Vec<_> = routine
            .exercises
            .iter()
            .filter(|e| e.exercise_id == exercise_id && e.section == Section::Workout)
            .flat_map(|e| &e.sets)
            .filter(|s| offer::is_working(s.set_type))
            .collect();
        let last = history::last_time(&self.db, exercise_id, Section::Workout)?;
        let saved = settings::get(&self.db)?;
        let chosen = saved.weight_steps.get(exercise_id).copied();
        let kind = catalog::get(&self.db, exercise_id)?.kind;
        let step = offer::step_up(kind, &planned, true, &last, saved.pounds, chosen);
        Ok(step)
    }

    /// The pauses between ticked sets, warm-ups and the parts around the workout left out, of each row of the given workouts.
    fn pauses(&self, workouts: &str, of: &str) -> Result<BTreeMap<(i64, i64), Vec<i64>>> {
        let mut statement = self.db.prepare(&format!(
            "SELECT e.workout_id, e.id, s.done_at_ms FROM workout_exercises e
             JOIN workout_sets s ON s.workout_exercise_id = e.id
             WHERE {workouts} AND s.done_at_ms IS NOT NULL AND s.set_type <> '\"WarmUp\"'
                 AND e.section = '\"Workout\"'
             ORDER BY e.id, s.done_at_ms"
        ))?;
        let found = statement.query_map([of], |r| {
            Ok((
                r.get::<_, i64>(0)?,
                r.get::<_, i64>(1)?,
                r.get::<_, i64>(2)?,
            ))
        })?;
        let mut pauses: BTreeMap<(i64, i64), Vec<i64>> = BTreeMap::new();
        let mut before: Option<(i64, i64)> = None;
        for item in found {
            let (workout, row, at) = item?;
            if let Some((_, last)) = before.filter(|b| b.0 == row) {
                let gap = at - last;
                // Sets ticked together afterwards say nothing of a rest.
                if (10_000..=LONGEST_REST_MS).contains(&gap) {
                    pauses.entry((workout, row)).or_default().push(gap / 1000);
                }
            }
            before = Some((row, at));
        }
        Ok(pauses)
    }

    /// The pause usually taken between sets of an exercise, from its latest twenty workouts. None
    /// with fewer than five workouts or twenty pauses. It includes doing the set.
    pub fn rest_taken(&self, exercise_id: &str) -> Result<Option<i64>> {
        ensure!(!exercise_id.is_empty(), "No exercise");
        let pauses = self.pauses(
            "e.exercise_id = ?1 AND e.workout_id IN (
                 SELECT w.id FROM workouts w JOIN workout_exercises x ON x.workout_id = w.id
                 WHERE x.exercise_id = ?1 AND w.ended_ms IS NOT NULL
                 GROUP BY w.id ORDER BY w.started_ms DESC LIMIT 20)",
            exercise_id,
        )?;
        let workouts: std::collections::HashSet<i64> = pauses.keys().map(|k| k.0).collect();
        let all: Vec<i64> = pauses.into_values().flatten().collect();
        if workouts.len() < 5 || all.len() < 20 {
            return Ok(None);
        }
        Ok(median(all))
    }

    /// For each row of a workout with two pauses or more, the middle one.
    pub fn rests_of(&self, workout_id: i64) -> Result<Vec<RowRest>> {
        let pauses = self.pauses("e.workout_id = ?1", &workout_id.to_string())?;
        Ok(pauses
            .into_iter()
            .filter(|(_, p)| p.len() > 1)
            .filter_map(|((_, row), p)| {
                Some(RowRest {
                    workout_exercise_id: row,
                    seconds: median(p)?,
                })
            })
            .collect())
    }
}
