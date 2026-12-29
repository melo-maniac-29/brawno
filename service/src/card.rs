//! What a list shows of a plan: enough for the phone to say which days, which muscles and how long,
//! without the file.
use std::collections::BTreeMap;

use fit_plan::{Plan, Sets};
use serde::Serialize;

#[derive(Serialize)]
struct Card<'a> {
    /// Monday first: that day's routine, or null for rest.
    week: Vec<Option<u32>>,
    /// Each exercise: its id, and the seconds its sets work and rest.
    routines: Vec<Vec<(&'a str, i64, i64)>>,
    /// The main muscle of each exercise the author made.
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    own: BTreeMap<&'a str, &'a str>,
}

/// The work of one set, as the app counts it (`lib/library/wording.dart`): its time, or three
/// seconds a rep in the middle of its range.
fn work(sets: &Sets) -> i64 {
    match (sets.seconds, sets.reps) {
        (Some(seconds), _) => seconds,
        (None, Some((low, high))) => ((low + high) * 3 + 1) / 2,
        (None, None) if sets.metres.is_some() => 60,
        (None, None) => 30,
    }
}

pub fn card(plan: &Plan) -> serde_json::Result<String> {
    serde_json::to_string(&Card {
        week: plan.week_days(),
        routines: plan
            .routines
            .iter()
            .map(|r| {
                r.exercises
                    .iter()
                    .map(|e| {
                        let (mut working, mut resting) = (0, 0);
                        for s in &e.sets {
                            working += s.count as i64 * work(s);
                            resting += s.count as i64 * s.rest;
                        }
                        (e.id.as_str(), working, resting)
                    })
                    .collect()
            })
            .collect(),
        own: plan
            .exercises
            .iter()
            .map(|e| (e.id.as_str(), e.muscle.as_str()))
            .collect(),
    })
}
