//! Planned workouts: a team workout with a day, "meet" in code and never on a screen.
//!
//! The requests are under `/v1/meets`; `GET /v1/me/inbox` lists them. There is no socket: the phone
//! asks when the app is opened, at most every 15 minutes, after its own changes, and when a message
//! ([`crate::push`]) says that something is new.
//!
//! A change of a day or time raises [`Meet::version`] and asks everybody again. Changes and answers
//! say which version they are about, so that one made without internet, after the other side moved
//! on, is refused with [`crate::Code::Changed`], with nothing of it done, and the phone can show what
//! is true now.

use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;

use crate::Person;

/// The most people in one, the host included.
pub const PEOPLE: usize = crate::team::GROUP;
/// The most dates one holds at a time. A weekly one gets the next ones from the host's phone.
pub const DATES: usize = 8;

/// A date: the moment, and how many minutes the host's clock is then ahead of UTC.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Date(pub i64, pub i32);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Answer {
    /// Has not opened it. Told to the host alone; others read it as `seen`.
    New,
    /// Has opened it and not answered.
    Seen,
    Yes,
    No,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Asked {
    #[serde(flatten)]
    pub person: Person,
    pub answer: Answer,
    /// The moments of a weekly one that they are not coming to.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub skipped: Vec<i64>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Meet {
    pub id: String,
    pub host: Person,
    /// For the host alone. Whoever holds it may look and answer.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub code: Option<String>,
    pub starts: Vec<Date>,
    /// The newest moment it ever had: the next weekly dates come after it.
    pub last_start: i64,
    pub every: bool,
    pub version: i64,
    /// Grows when the workout changes or a date is taken out: the phone asks again, and a change
    /// made without knowing is refused.
    pub plan_version: i64,
    /// The workout's name.
    pub title: String,
    pub people: Vec<Asked>,
    /// Who of them, the host included, is in the team workout of a date now: the date and their account.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub started: Vec<(i64, String)>,
}

/// `GET /v1/meets/{id}`, and what a change answers with.
#[derive(Debug, Serialize, Deserialize)]
pub struct Detail {
    #[serde(flatten)]
    pub meet: Meet,
    /// The plan file, with its one workout.
    pub plan: Box<RawValue>,
}

/// `GET /v1/me/inbox`. One that was there and is not now, with dates still to come, was cancelled.
#[derive(Debug, Serialize, Deserialize)]
pub struct Inbox {
    /// The service's clock, which says what is over.
    pub now: i64,
    pub meets: Vec<Meet>,
    /// There are more than are given here, so a missing one says nothing.
    pub more: bool,
}

/// `PUT /v1/meets/{id}`.
#[derive(Debug, Serialize, Deserialize)]
pub struct Change {
    pub plan: Box<RawValue>,
    /// Oldest first; exactly one unless `every`.
    pub starts: Vec<Date>,
    #[serde(default)]
    pub every: bool,
    /// Friends to ask. Who is asked already stays.
    #[serde(default)]
    pub people: Vec<String>,
    /// People to take out. The code is then a new one.
    #[serde(default)]
    pub remove: Vec<String>,
    /// The version changed, or none to make it. Making one that is there changes nothing.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub version: Option<i64>,
    /// The `plan_version` changed; goes with `version`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub plan_version: Option<i64>,
    /// The one date of a weekly one that `starts` has at another time: that alone moves. Nobody is
    /// asked again, and it cannot be the last date nor go past it, as later ones are counted from it.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub moving: Option<i64>,
}

/// `POST /v1/meets/look`.
#[derive(Debug, Serialize, Deserialize)]
pub struct Look {
    pub code: String,
}

/// What one is asked into by a code, before answering.
#[derive(Debug, Serialize, Deserialize)]
pub struct Preview {
    pub id: String,
    pub host: Person,
    pub starts: Vec<Date>,
    pub every: bool,
    pub version: i64,
    pub plan: Box<RawValue>,
}

/// `PUT /v1/meets/{id}/answer`.
#[derive(Debug, Serialize, Deserialize)]
pub struct Reply {
    /// `yes` or `no`.
    pub answer: Answer,
    pub version: i64,
    /// One date of a weekly one, without touching the answer to the rest.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub start: Option<i64>,
    /// The first time, for one who was not asked by name.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub code: Option<String>,
}

/// `POST /v1/meets/{id}/start`, answered as `POST /v1/teams`.
#[derive(Debug, Serialize, Deserialize)]
pub struct Start {
    /// The date's moment.
    pub start: i64,
}
