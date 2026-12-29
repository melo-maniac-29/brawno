//! What a list shows of a plan: enough for the phone to say which days, which muscles and how long,
//! without the file.
use std::collections::BTreeMap;

use fit_plan::{Exercise, Part, Plan, Sets};
use serde::Serialize;

#[derive(Serialize)]
struct Card<'a> {
    /// Monday first: that day's routine, or null for rest.
    week: Vec<Option<u32>>,
    /// Each exercise: its id, and the seconds its sets work and rest.
    routines: Vec<Vec<(&'a str, i64, i64)>>,
    /// Each routine's warm-up and stretch exercises, at its start and its end. Left out where no
    /// routine has any.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    around: Vec<(usize, usize)>,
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
    // Warm-up, workout, stretch, as the app shows them, whatever the order in the file.
    let routines: Vec<Vec<&Exercise>> = plan
        .routines
        .iter()
        .map(|r| {
            let mut exercises: Vec<_> = r.exercises.iter().collect();
            exercises.sort_by_key(|e| e.part);
            exercises
        })
        .collect();
    let count = |exercises: &[&Exercise], part| exercises.iter().filter(|e| e.part == part).count();
    let mut around: Vec<_> = routines
        .iter()
        .map(|r| (count(r, Part::WarmUp), count(r, Part::Stretch)))
        .collect();
    if around.iter().all(|&counts| counts == (0, 0)) {
        around.clear();
    }
    serde_json::to_string(&Card {
        week: plan.week_days(),
        routines: routines
            .iter()
            .map(|r| {
                r.iter()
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
        around,
        own: plan
            .exercises
            .iter()
            .map(|e| (e.id.as_str(), e.muscle.as_str()))
            .collect(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_card_puts_the_parts_in_order_and_says_how_many_are_around_the_workout() {
        let plan = |parts: &str| {
            let text = format!(
                r#"{{"format":1,"title":"T","place":"none","days":1,"routines":[{{"name":"D","exercises":[{parts}]}}]}}"#
            );
            card(&fit_plan::read(&text, |_| Some(false)).unwrap()).unwrap()
        };
        let one = |id: &str, part: &str| {
            format!(r#"{{"id":"{id}",{part}"sets":[{{"reps":[10,10],"rest":0}}]}}"#)
        };
        let both = [
            one("stretch", r#""part":"stretch","#),
            one("lift", ""),
            one("warm", r#""part":"warm-up","#),
        ]
        .join(",");
        assert_eq!(
            plan(&both),
            r#"{"week":[0,null,null,null,null,null,null],"routines":[[["warm",30,0],["lift",30,0],["stretch",30,0]]],"around":[[1,1]]}"#
        );
        assert!(!plan(&one("lift", "")).contains("around"));
    }

    /// The cards of the shipped plans, which `test/online/published_test.dart` reads with the app's own
    /// code to hold the two ways of saying how long a plan takes to each other. Written by
    /// `UPDATE_CARDS=1 cargo test`.
    #[test]
    fn the_shipped_plans_have_the_cards_the_app_is_tested_with() {
        let root = concat!(env!("CARGO_MANIFEST_DIR"), "/..");
        let mut files: Vec<_> = std::fs::read_dir(format!("{root}/assets/plans"))
            .unwrap()
            .map(|f| f.unwrap().path())
            .collect();
        files.sort();
        let cards: Vec<String> = files
            .iter()
            .map(|path| {
                let text = std::fs::read_to_string(path).unwrap();
                let plan = fit_plan::read(&text, crate::catalog::is_timed).unwrap();
                let name = path.file_name().unwrap().to_str().unwrap();
                format!("\"{name}\": {}", card(&plan).unwrap())
            })
            .collect();
        let now = format!("{{\n{}\n}}\n", cards.join(",\n"));
        let kept = format!("{root}/test/online/shipped_cards.json");
        if std::env::var_os("UPDATE_CARDS").is_some() {
            std::fs::write(&kept, &now).unwrap();
        }
        assert_eq!(
            std::fs::read_to_string(&kept).unwrap_or_default(),
            now,
            "run UPDATE_CARDS=1 cargo test in service/"
        );
    }
}
