//! What a person chose to show on their profile: three parts and one yes or no. The phone works each
//! part out and sends the whole of each; the service keeps the latest and adds to nothing.
//! No sets, notes, body weight or times of day are in any of it.

use serde::{Deserialize, Serialize};

/// The most one [`Shown`] may be, as bytes of JSON.
pub const MAX_BYTES: usize = 1024;
/// Weeks in [`Year::weeks`].
pub const WEEKS: usize = 52;
/// The most months in [`Lift::weights`].
pub const MONTHS: usize = 12;
/// The most bytes of UTF-8 in [`Day::name`] as written in JSON, where `"` and `\` are two: 60 Latin
/// letters, or 20 Malayalam ones. The app shortens a longer one. So every week fits in [`MAX_BYTES`].
pub const DAY_NAME: usize = 60;

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Audience {
    #[default]
    Nobody,
    /// Those who follow each other, both 18 or older.
    Friends,
    /// Every signed-in account of 18 or older. Never for the week.
    Anyone,
}

/// One part and who sees it.
#[derive(Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Part<T> {
    #[serde(rename = "for")]
    pub audience: Audience,
    /// Left out with `nobody`, and while there is nothing to show yet.
    #[serde(default = "Option::default", skip_serializing_if = "Option::is_none")]
    pub data: Option<T>,
}

impl<T> Default for Part<T> {
    fn default() -> Self {
        Part {
            audience: Audience::Nobody,
            data: None,
        }
    }
}

/// Weeks that are over, never the running one: whoever looks every evening must not learn the days.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Year {
    /// [`WEEKS`] characters, oldest first: `0` to `9` workouts in the week, `-` before the very first.
    pub weeks: String,
    /// The Monday of the last of them, `YYYY-MM-DD`.
    pub to: String,
}

/// One exercise over time.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Lift {
    /// An id of the app's own catalogue.
    pub exercise: String,
    /// The reps done most; every weight is for these.
    pub reps: u32,
    /// The month of the first weight, `YYYY-MM`.
    pub from: String,
    /// Grams, the heaviest of each month from `from` on: at most [`MONTHS`], null for a month
    /// without, the first and last never null. From weeks that are over alone.
    pub weights: Vec<Option<u32>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Week {
    /// Its Monday, `YYYY-MM-DD`.
    pub of: String,
    /// Monday to Sunday: exactly seven.
    pub days: Vec<Option<Day>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Day {
    /// Of the workout that is planned or was done.
    pub name: String,
    /// How many workouts were done that day, `0` to `9`.
    pub done: u32,
}

/// What is stored: the answer of `GET` and `PUT /v1/me/shown`. A later part may be added to it.
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Shown {
    /// 0 before the first.
    pub n: i64,
    #[serde(default)]
    pub year: Part<Year>,
    #[serde(default)]
    pub lift: Part<Lift>,
    #[serde(default)]
    pub week: Part<Week>,
    /// May my name be on friends' pictures.
    #[serde(default)]
    pub may_name: bool,
}

/// The request of `PUT /v1/me/shown`. What is left out stays as stored, so that an app that does not
/// know a later part never deletes it. `null` is refused: only `{"for":"nobody"}` deletes.
#[derive(Debug, Default, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ShownEdit {
    /// The last answer's `n` plus one, never a time. A request that is not above the stored `n` can
    /// only take away. If the answer differs from what was sent, the app takes the answer.
    pub n: i64,
    #[serde(
        default,
        deserialize_with = "present",
        skip_serializing_if = "Option::is_none"
    )]
    pub year: Option<Part<Year>>,
    #[serde(
        default,
        deserialize_with = "present",
        skip_serializing_if = "Option::is_none"
    )]
    pub lift: Option<Part<Lift>>,
    #[serde(
        default,
        deserialize_with = "present",
        skip_serializing_if = "Option::is_none"
    )]
    pub week: Option<Part<Week>>,
    #[serde(
        default,
        deserialize_with = "present",
        skip_serializing_if = "Option::is_none"
    )]
    pub may_name: Option<bool>,
}

/// A field that is there holds a value: `null` would else count as left out, and what the sender
/// meant to delete would stay.
fn present<'de, D, T>(from: D) -> Result<Option<T>, D::Error>
where
    D: serde::Deserializer<'de>,
    T: Deserialize<'de>,
{
    T::deserialize(from).map(Some)
}
