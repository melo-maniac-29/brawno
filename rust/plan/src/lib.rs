//! Plan files: sets of routines that people share, described in docs/plan-format.md. The app and the
//! online service both use this, so they agree on what a good plan is. A file is never trusted.
use std::collections::HashMap;

use anyhow::{ensure, Context, Result};
use serde::{Deserialize, Serialize};

/// The newest format this code reads.
pub const FORMAT: u32 = 1;
pub const MAX_BYTES: usize = 256 * 1024;
const MAX_ROUTINES: usize = 14;
const MAX_EXERCISES: usize = 30;
const MAX_SETS: usize = 20;
const MAX_OWN: usize = 50;
/// Marks an exercise that the file itself describes.
pub const OWN: &str = "own:";

pub const MUSCLES: &[&str] = &[
    "Chest",
    "Lats",
    "Upper Back",
    "Lower Back",
    "Traps",
    "Quads",
    "Glutes",
    "Hamstrings",
    "Calves",
    "Adductors",
    "Abductors",
    "Hip Flexors",
    "Tibialis",
    "Front Delts",
    "Side Delts",
    "Rear Delts",
    "Biceps",
    "Triceps",
    "Forearms",
    "Core",
    "Obliques",
    "Neck",
];

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Plan {
    pub format: u32,
    pub title: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub about: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub author: String,
    pub place: Place,
    pub days: i64,
    /// Monday to Sunday: which routine each day has, or rest. See [`Plan::week_days`].
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub week: Option<Vec<Option<u32>>>,
    /// Exercises the author made, which other phones do not have.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub exercises: Vec<OwnExercise>,
    pub routines: Vec<Routine>,
}

impl Plan {
    /// Seven entries, Monday first: the index of that day's routine, or None for rest. Without a
    /// `week` in the file, `days` spreads the routines over it.
    pub fn week_days(&self) -> Vec<Option<u32>> {
        match &self.week {
            Some(week) => week.clone(),
            None => spread(self.days, self.routines.len()),
        }
    }
}

/// A week for `routines` routines done on `days` days, taking them in turn.
pub fn spread(days: i64, routines: usize) -> Vec<Option<u32>> {
    let days: &[usize] = match days {
        1 => &[0],
        2 => &[0, 3],
        3 => &[0, 2, 4],
        4 => &[0, 1, 3, 4],
        5 => &[0, 1, 2, 3, 4],
        6 => &[0, 1, 2, 3, 4, 5],
        _ => &[0, 1, 2, 3, 4, 5, 6],
    };
    let mut week = vec![None; 7];
    for (turn, &day) in days.iter().enumerate() {
        week[day] = (turn % routines.max(1)).try_into().ok();
    }
    week
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Place {
    Gym,
    Dumbbells,
    None,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum Kind {
    WeightReps,
    BodyweightReps,
    BodyweightAdded,
    BodyweightAssisted,
    Duration,
    DistanceDuration,
}

impl Kind {
    pub fn is_timed(self) -> bool {
        matches!(self, Kind::Duration | Kind::DistanceDuration)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct OwnExercise {
    /// `own:` and 32 hexadecimal digits: the same exercise has the same id in every file.
    pub id: String,
    pub name: String,
    pub kind: Kind,
    pub muscle: String,
    /// The shipped exercise whose 3D movement it borrows.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub movement: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Routine {
    pub name: String,
    pub exercises: Vec<Exercise>,
}

/// Which part of a session an exercise belongs to. Parts stand in this order. Not to be confused
/// with [`SetType::WarmUp`], a lighter set of a lifting exercise.
#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum Part {
    WarmUp,
    #[default]
    Workout,
    Stretch,
}

impl Part {
    pub fn is_workout(&self) -> bool {
        *self == Part::Workout
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Exercise {
    pub id: String,
    /// Left out means the workout.
    #[serde(default, skip_serializing_if = "Part::is_workout")]
    pub part: Part,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub notes: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub swaps: Vec<String>,
    pub sets: Vec<Sets>,
}

/// One or more sets that are the same.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Sets {
    #[serde(default = "one", skip_serializing_if = "is_one")]
    pub count: usize,
    #[serde(rename = "type", default, skip_serializing_if = "SetType::is_normal")]
    pub set_type: SetType,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reps: Option<(i64, i64)>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub seconds: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub metres: Option<i64>,
    pub rest: i64,
}

fn one() -> usize {
    1
}

fn is_one(n: &usize) -> bool {
    *n == 1
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SetType {
    #[default]
    Normal,
    WarmUp,
    Drop,
    Failure,
}

impl SetType {
    fn is_normal(&self) -> bool {
        *self == SetType::Normal
    }
}

/// Read first, so a newer file says so instead of failing on something we do not know.
#[derive(Deserialize)]
struct Header {
    format: u32,
}

/// Reads and checks a plan. `is_timed` answers for the shipped exercises, and None for any other id.
pub fn read(json: &str, is_timed: impl Fn(&str) -> Option<bool>) -> Result<Plan> {
    parse(json, is_timed, |_| {})
}

/// For plans about to be published: also refuses fields we do not know, which are mostly typos.
/// The app itself skips them, so that a newer plan with an extra field still opens in it.
pub fn read_strictly(json: &str, is_timed: impl Fn(&str) -> Option<bool>) -> Result<Plan> {
    let mut unknown = Vec::new();
    let plan = parse(json, is_timed, |field| unknown.push(field))?;
    ensure!(unknown.is_empty(), "Unknown fields: {}", unknown.join(", "));
    Ok(plan)
}

/// Goes through a good file once: the online service has little processor time for each request.
fn parse(
    json: &str,
    is_timed: impl Fn(&str) -> Option<bool>,
    mut unknown: impl FnMut(String),
) -> Result<Plan> {
    ensure!(json.len() <= MAX_BYTES, "This plan is too large");
    let mut reader = serde_json::Deserializer::from_str(json);
    let parsed: serde_json::Result<Plan> =
        serde_ignored::deserialize(&mut reader, |path| unknown(path.to_string()))
            .and_then(|plan| reader.end().map(|()| plan));
    // A newer file may not parse at all, so what it says about itself is read before giving up.
    let format = match &parsed {
        Ok(plan) => plan.format,
        Err(_) => {
            serde_json::from_str::<Header>(json)
                .context("This plan is not valid")?
                .format
        }
    };
    ensure!(
        format <= FORMAT,
        "This plan needs a newer version of the app"
    );
    let mut plan = parsed.context("This plan is not valid")?;
    check(&mut plan, is_timed)?;
    Ok(plan)
}

/// Checks a plan and writes it, so nothing is shared that would be refused elsewhere.
pub fn write(mut plan: Plan, is_timed: impl Fn(&str) -> Option<bool>) -> Result<String> {
    check(&mut plan, is_timed)?;
    let json = serde_json::to_string_pretty(&plan)?;
    ensure!(json.len() <= MAX_BYTES, "This plan is too large");
    Ok(json)
}

fn check(plan: &mut Plan, is_timed: impl Fn(&str) -> Option<bool>) -> Result<()> {
    needed(&mut plan.title, "title")?;
    text(&mut plan.about, "description", 500)?;
    text(&mut plan.author, "author", 80)?;
    ensure!(
        (1..=7).contains(&plan.days),
        "The days a week are not valid"
    );
    ensure!(
        plan.exercises.len() <= MAX_OWN,
        "A plan brings at most {MAX_OWN} exercises of its own"
    );
    let mut own = HashMap::new();
    for exercise in &mut plan.exercises {
        check_own(exercise, &is_timed)?;
        let twice = own.insert(exercise.id.clone(), exercise.kind.is_timed());
        ensure!(twice.is_none(), "{} is described twice", exercise.id);
    }
    ensure!(
        (1..=MAX_ROUTINES).contains(&plan.routines.len()),
        "A plan has 1 to {MAX_ROUTINES} workouts"
    );
    let known = |id: &str| own.get(id).copied().or_else(|| is_timed(id));
    for routine in &mut plan.routines {
        needed(&mut routine.name, "workout name")?;
        let name = &routine.name;
        ensure!(
            (1..=MAX_EXERCISES).contains(&routine.exercises.len()),
            "{name} needs 1 to {MAX_EXERCISES} exercises"
        );
        for exercise in &mut routine.exercises {
            let id = exercise.id.clone();
            check_exercise(exercise, known).with_context(|| format!("{name}, {id}"))?;
        }
    }
    if let Some(week) = &plan.week {
        check_week(week, plan.routines.len())?;
        let training = week.iter().flatten().count() as i64;
        ensure!(
            training == plan.days,
            "The plan says {} days a week, but has workouts on {training}",
            plan.days
        );
    }
    Ok(())
}

fn check_week(week: &[Option<u32>], routines: usize) -> Result<()> {
    ensure!(week.len() == 7, "A plan has 7 days");
    let mut used = vec![false; routines];
    for &index in week.iter().flatten() {
        let routine = used.get_mut(index as usize);
        *routine.with_context(|| format!("The plan has no workout {index}"))? = true;
    }
    ensure!(
        week.iter().any(Option::is_some),
        "Every day of the plan is rest"
    );
    ensure!(
        used.iter().all(|&u| u),
        "Every workout needs a day in the plan"
    );
    Ok(())
}

fn check_own(exercise: &mut OwnExercise, is_timed: impl Fn(&str) -> Option<bool>) -> Result<()> {
    let digits = exercise.id.strip_prefix(OWN).unwrap_or("");
    ensure!(
        digits.len() == 32
            && digits
                .bytes()
                .all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')),
        "{} is not a valid id for an exercise of your own",
        exercise.id
    );
    needed(&mut exercise.name, "exercise name")?;
    ensure!(
        MUSCLES.contains(&exercise.muscle.as_str()),
        "Unknown muscle: {}",
        exercise.muscle
    );
    if let Some(id) = &exercise.movement {
        ensure!(is_timed(id).is_some(), "There is no exercise called {id}");
    }
    Ok(())
}

fn check_exercise(exercise: &mut Exercise, known: impl Fn(&str) -> Option<bool>) -> Result<()> {
    for id in exercise.swaps.iter().chain([&exercise.id]) {
        ensure!(known(id).is_some(), "There is no exercise called {id}");
    }
    ensure!(
        exercise.swaps.len() <= MAX_EXERCISES,
        "There are too many swaps"
    );
    text(&mut exercise.notes, "note", 500)?;
    let count = exercise
        .sets
        .iter()
        .fold(0usize, |total, s| total.saturating_add(s.count));
    ensure!(
        (1..=MAX_SETS).contains(&count) && exercise.sets.iter().all(|s| s.count > 0),
        "An exercise has 1 to {MAX_SETS} sets"
    );
    let timed = known(&exercise.id) == Some(true);
    exercise.sets.iter().try_for_each(|s| check_sets(s, timed))
}

fn check_sets(sets: &Sets, timed: bool) -> Result<()> {
    ensure!((0..=3600).contains(&sets.rest), "The rest is not valid");
    if timed {
        ensure!(
            sets.reps.is_none(),
            "This exercise is done for time, not reps"
        );
        for n in [sets.seconds, sets.metres].into_iter().flatten() {
            ensure!(
                (1..=100_000).contains(&n),
                "A time or distance is not valid"
            );
        }
    } else {
        ensure!(
            sets.seconds.is_none() && sets.metres.is_none(),
            "This exercise is counted in reps"
        );
        if let Some((low, high)) = sets.reps {
            ensure!(
                1 <= low && low <= high && high <= 1000,
                "The reps are not valid"
            );
        }
    }
    Ok(())
}

/// Trims, and refuses what is too long or would be invisible or misleading on a screen.
pub fn text(value: &mut String, what: &str, longest: usize) -> Result<()> {
    *value = value.trim().to_string();
    ensure!(
        value.chars().count() <= longest,
        "The {what} is longer than {longest} letters"
    );
    let letters: Vec<char> = value.chars().collect();
    // Persian, Indian scripts and emoji join or part two visible letters with these.
    let joiner = |c: char| matches!(c, '\u{200c}' | '\u{200d}');
    // These only change how the letter before them looks.
    let supplement = |c: char| matches!(c, '\u{e0100}'..='\u{e01ef}');
    let selector = |c: char| matches!(c, '\u{fe00}'..='\u{fe0f}') || supplement(c);
    let visible = |c: &char| !c.is_whitespace() && !joiner(*c) && !selector(*c);
    let misplaced = letters.iter().enumerate().any(|(i, &c)| {
        joiner(c)
            && !(i > 0
                && (visible(&letters[i - 1]) || selector(letters[i - 1]))
                && letters.get(i + 1).is_some_and(visible))
    });
    // Those for ideographs also need something to carry them.
    let adrift = letters
        .iter()
        .enumerate()
        .any(|(i, &c)| supplement(c) && !(i > 0 && visible(&letters[i - 1])));
    ensure!(
        !misplaced
            && !adrift
            && (letters.is_empty() || letters.iter().any(visible))
            && !letters
                .iter()
                .any(|&c| (c.is_control() && c != '\n') || hidden(c)),
        "The {what} has letters that cannot be shown"
    );
    Ok(())
}

/// Characters that show nothing, or change the direction of the text around them.
fn hidden(c: char) -> bool {
    matches!(c,
        '\u{ad}' | '\u{34f}' | '\u{61c}' | '\u{115f}' | '\u{1160}' | '\u{17b4}' | '\u{17b5}'
        | '\u{180b}'..='\u{180f}' | '\u{200b}' | '\u{200e}' | '\u{200f}' | '\u{2028}'..='\u{202e}'
        | '\u{2060}'..='\u{206f}' | '\u{2800}' | '\u{3164}' | '\u{feff}' | '\u{ffa0}'
        | '\u{fff9}'..='\u{fffb}' | '\u{13430}'..='\u{1343f}' | '\u{1bca0}'..='\u{1bca3}'
        | '\u{1d159}' | '\u{1d173}'..='\u{1d17a}' | '\u{e0000}'..='\u{e007f}')
}

/// A name: something to show, on one line.
fn needed(value: &mut String, what: &str) -> Result<()> {
    text(value, what, 80)?;
    ensure!(!value.is_empty(), "The {what} is missing");
    ensure!(!value.contains('\n'), "The {what} is more than one line");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn allowed(value: &str) -> bool {
        text(&mut value.to_string(), "name", 80).is_ok()
    }

    #[test]
    fn what_cannot_be_seen_or_turns_text_round_is_refused() {
        for c in "\u{ad}\u{34f}\u{61c}\u{115f}\u{1160}\u{17b4}\u{180e}\u{200b}\u{200e}\u{200f}\u{2028}\u{2029}\u{202e}\u{2060}\u{2064}\u{2066}\u{206f}\u{2800}\u{3164}\u{feff}\u{ffa0}\u{fff9}\u{1d173}\u{e0041}".chars() {
            assert!(!allowed(&format!("a{c}b")), "U+{:04X}", u32::from(c));
        }
        // Nothing but marks that only change another letter.
        for only in [
            "\u{fe0f}",
            "\u{200d}",
            "\u{200c} \u{200c}",
            "\u{fe00}\u{fe0f}",
        ] {
            assert!(!allowed(only), "{only:?}");
        }
    }

    #[test]
    fn more_that_cannot_be_seen_is_refused() {
        for c in "\u{13430}\u{1343f}\u{1d159}\u{1bca0}\u{1bca3}".chars() {
            assert!(!allowed(&format!("a{c}b")), "U+{:04X}", u32::from(c));
        }
        // These choose the shape of an ideograph, and need one before them.
        assert!(allowed("葛\u{e0100}"));
        assert!(allowed("辻\u{e01ef}元"));
        for alone in [
            "\u{e0100}",
            "\u{e0100}a",
            "a \u{e01ef}b",
            "a\u{e0100}\u{e0101}",
        ] {
            assert!(!allowed(alone), "{alone:?}");
        }
    }

    #[test]
    fn joiners_stay_between_visible_characters() {
        // Persian, Hindi and emoji need them.
        for good in [
            "می\u{200c}خواهم",
            "क्\u{200d}ष",
            "👩\u{200d}🚀",
            "❤\u{fe0f}\u{200d}🔥",
            "Legs 🏋\u{fe0f}",
            "",
        ] {
            assert!(allowed(good), "{good:?}");
        }
        for bad in [
            "a\u{200d}",
            "\u{200c}a",
            "a \u{200d}b",
            "a\u{200d} b",
            "a\u{200c}\u{200d}b",
        ] {
            assert!(!allowed(bad), "{bad:?}");
        }
    }

    #[test]
    fn a_name_is_one_line() {
        for what in ["title", "workout name"] {
            assert!(needed(&mut "two\nlines".to_string(), what).is_err());
        }
        assert!(allowed("a note\nof two lines"));
    }
}
