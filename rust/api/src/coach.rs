//! Personal trainers. A trainer invites with a code, a client accepts, and from then on the client's
//! week, date changes and finished workouts are shared with that trainer.
//!
//! [`Sync`] and [`PlanChanges`] need no `Write-Id`: sending one again changes nothing, because a
//! workout is its own key and every plan change carries an id of its own.

use fit_plan::Part;
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;

use crate::Person;

/// The newest form of [`Sync`] and [`PlanChanges`] the service reads. A phone sends the one it writes.
pub const VERSION: u32 = 1;
/// The largest [`Sync`] or [`PlanChanges`] body.
pub const MAX_SYNC: usize = 256 * 1024;
/// Workouts in one [`Sync`], and in one page of them.
pub const MAX_WORKOUTS: usize = 50;
/// Sets in one workout. One with more is not sent, and left out if it is.
pub const MAX_SETS: usize = 200;
/// Plan changes in one request.
pub const MAX_CHANGES: usize = 20;
/// Body weights in one request, and deleted ones.
pub const MAX_WEIGHTS: usize = 100;
/// The largest week or routine of one [`Change`].
pub const MAX_VALUE: usize = 64 * 1024;
/// The key of the week's slot. A date's slot is `date:YYYY-MM-DD`.
pub const WEEK: &str = "week";

fn version() -> u32 {
    VERSION
}

/// Makes an invitation: a code to pass on, or with `to`, one only that mutual follow can accept.
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Invite {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub to: Option<String>,
}

/// An invitation, as the trainer sees it.
#[derive(Debug, Serialize, Deserialize)]
pub struct Invited {
    pub code: String,
    pub expires_at: i64,
    /// The one it is for. None for a code anyone can use once.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub to: Option<String>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Redeem {
    pub code: String,
}

/// An invitation, as the one invited sees it.
#[derive(Debug, Serialize, Deserialize)]
pub struct Invitation {
    pub code: String,
    pub from: Person,
    pub expires_at: i64,
}

/// What the client shares besides the week, date changes and workouts from the first day. All off
/// unless the client says so.
#[derive(Debug, Default, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Sharing {
    /// Workouts finished before the first day.
    #[serde(default)]
    pub history: bool,
    /// Body weight.
    #[serde(default)]
    pub weight: bool,
    /// Notes, of workouts and of the exercises in the week.
    #[serde(default)]
    pub notes: bool,
}

/// What is shared from now on.
#[derive(Debug, Serialize, Deserialize)]
pub struct Share {
    /// [`Trainer::relation`] it was chosen for.
    pub relation: String,
    #[serde(flatten)]
    pub sharing: Sharing,
}

/// Sent after the person has read what will be shared.
#[derive(Debug, Serialize, Deserialize)]
pub struct Accept {
    pub code: String,
    /// The start of today on the phone: workouts ended from then on are shared.
    pub from_ms: i64,
    #[serde(flatten)]
    pub sharing: Sharing,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct End {
    /// [`Trainer::relation`] of the one that ends.
    pub relation: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Trainer {
    /// Changes when coaching starts again: everything the phone kept about the last one is over.
    pub relation: String,
    pub person: Person,
    pub from_ms: i64,
    pub sharing: Sharing,
}

/// Your coaching as a client.
#[derive(Debug, Serialize, Deserialize)]
pub struct MyCoaching {
    pub trainer: Option<Trainer>,
    pub invites: Vec<Invitation>,
}

/// What a trainer's list shows of one client. Bit 0 of the masks is Monday.
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Summary {
    pub last_trained: Option<i64>,
    /// The Monday the masks are about. In another week, nothing is done yet.
    pub week_of: Option<String>,
    pub planned: u8,
    pub done: u8,
    /// What the client asks to have back: bit 7 for anything, the others for the days it is about.
    /// An older service leaves it out.
    #[serde(default)]
    pub asks: u8,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Client {
    pub relation: String,
    pub person: Person,
    pub from_ms: i64,
    pub sharing: Sharing,
    pub summary: Summary,
}

/// One page of your clients. A trainer's phone that has read every page erases what it holds of any
/// relation that is not here. Paged by `next`.
#[derive(Debug, Serialize, Deserialize)]
pub struct Clients {
    pub items: Vec<Client>,
    pub next: Option<String>,
    /// How many clients you have.
    pub active: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Author {
    Client,
    Trainer,
}

/// One change of the week or of a coming date.
#[derive(Debug, Serialize, Deserialize)]
pub struct Change {
    /// Made by the phone, 16 to 64 letters, digits and hyphens.
    pub id: String,
    /// [`WEEK`] or `date:YYYY-MM-DD`.
    pub key: String,
    /// The slot's version the writer had seen, 0 if none.
    #[serde(default)]
    pub base: i64,
    /// A plan file (docs/plan-format.md): the seven days, or for a date one routine. Null is no week,
    /// or for a date, rest.
    #[serde(default)]
    pub value: Option<Box<RawValue>>,
    /// For a date: take the change back, so that the week says what is done.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub as_week: bool,
}

/// The week or one date, as it stands.
#[derive(Debug, Serialize, Deserialize)]
pub struct Slot {
    pub key: String,
    pub version: i64,
    pub author: Author,
    pub at: i64,
    pub value: Option<Box<RawValue>>,
    pub as_week: bool,
    /// Only when the trainer wrote it: what the client had before.
    pub was: Option<Box<RawValue>>,
    pub was_as_week: bool,
    /// The client has asked for what was before.
    pub asked: bool,
}

/// One line of the short history.
#[derive(Debug, Serialize, Deserialize)]
pub struct Entry {
    pub version: i64,
    pub key: String,
    pub author: Author,
    pub at: i64,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct Weight {
    pub at_ms: i64,
    pub grams: i64,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Training {
    /// The relation this is of. A `since` or `after` kept from another one starts again at 0.
    pub relation: String,
    /// Sent back as `since` to get only what changed after.
    pub seq: i64,
    pub slots: Vec<Slot>,
    pub log: Vec<Entry>,
    /// Ids of changes sent that were not applied: the client's to something the trainer had changed
    /// since, or anyone's to a date that has passed or is over 90 days off.
    pub lost: Vec<String>,
    /// The latest 100, only while the client shares them.
    pub weights: Vec<Weight>,
    /// The service's time, for a phone whose clock is wrong.
    #[serde(default)]
    pub now: i64,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Set {
    /// `normal`, `warm-up`, `drop` or `failure`.
    #[serde(rename = "type")]
    pub set_type: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub weight_g: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reps: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub seconds: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub metres: Option<i64>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Exercise {
    pub id: String,
    pub name: String,
    /// The part of the session, as in a plan file. Left out means the workout.
    #[serde(default, skip_serializing_if = "Part::is_workout")]
    pub part: Part,
    /// The sets that were done. None for a row of the workout part nothing was done of, which says
    /// that only a warm-up or a stretch was.
    pub sets: Vec<Set>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub notes: Option<String>,
}

/// A finished workout. Its key is `started_ms` and `uid`, neither of which changes.
#[derive(Debug, Serialize, Deserialize)]
pub struct Workout {
    /// The phone's id for it, 32 hexadecimal digits.
    pub uid: String,
    pub started_ms: i64,
    pub ended_ms: i64,
    /// The phone's date when it started, `YYYY-MM-DD`.
    pub date: String,
    pub name: String,
    pub exercises: Vec<Exercise>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub notes: Option<String>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Removed {
    pub uid: String,
    pub started_ms: i64,
}

/// Asks for what was before, or takes the asking back.
#[derive(Debug, Serialize, Deserialize)]
pub struct Ask {
    pub key: String,
    pub ask: bool,
    /// The slot's version this is about. An older one than the slot's is ignored.
    pub version: i64,
}

/// Everything the client's phone has to tell, answered with [`Training`].
#[derive(Debug, Serialize, Deserialize)]
pub struct Sync {
    #[serde(default = "version")]
    pub v: u32,
    /// The relation this is meant for. Another one is answered `not_found`.
    pub relation: String,
    #[serde(default)]
    pub since: i64,
    /// The Monday of the phone's current week, `YYYY-MM-DD`.
    pub week_of: String,
    /// When this was composed, by the phone's clock. A removed workout comes back only with a sync
    /// composed after the one that removed it, so that a late one does not bring it.
    #[serde(default)]
    pub sent_ms: i64,
    #[serde(default)]
    pub changes: Vec<Change>,
    #[serde(default)]
    pub workouts: Vec<Workout>,
    #[serde(default)]
    pub removed: Vec<Removed>,
    /// Kept only while body weight is shared.
    #[serde(default)]
    pub weights: Vec<Weight>,
    /// When the body weights deleted since were measured.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub unweighed: Vec<i64>,
    #[serde(default)]
    pub asks: Vec<Ask>,
}

/// The trainer's changes, answered with [`Training`].
#[derive(Debug, Serialize, Deserialize)]
pub struct PlanChanges {
    #[serde(default = "version")]
    pub v: u32,
    /// The client's [`Client::relation`]. Another one is answered `not_found`.
    pub relation: String,
    #[serde(default)]
    pub since: i64,
    pub changes: Vec<Change>,
}

/// A workout in the trainer's copy. `workout` is None once it is removed or no longer shared, and
/// then nothing but its id is told.
#[derive(Debug, Serialize, Deserialize)]
pub struct Logged {
    pub uid: String,
    pub workout: Option<Workout>,
}

/// Workouts in the order they arrived or changed. `after` is sent back to get what came since.
#[derive(Debug, Serialize, Deserialize)]
pub struct Log {
    pub relation: String,
    pub items: Vec<Logged>,
    pub after: i64,
    pub more: bool,
}

impl Sync {
    /// The length of every list and the most it may hold. All fields are named, so that a new list
    /// cannot be left out.
    pub fn lists(&self) -> [(usize, usize); 6] {
        let Sync {
            v: _,
            relation: _,
            since: _,
            week_of: _,
            sent_ms: _,
            changes,
            workouts,
            removed,
            weights,
            unweighed,
            asks,
        } = self;
        [
            (changes.len(), MAX_CHANGES),
            (workouts.len(), MAX_WORKOUTS),
            (removed.len(), MAX_WORKOUTS),
            (weights.len(), MAX_WEIGHTS),
            (unweighed.len(), MAX_WEIGHTS),
            (asks.len(), MAX_CHANGES),
        ]
    }
}

impl PlanChanges {
    /// As [`Sync::lists`].
    pub fn lists(&self) -> [(usize, usize); 1] {
        let PlanChanges {
            v: _,
            relation: _,
            since: _,
            changes,
        } = self;
        [(changes.len(), MAX_CHANGES)]
    }
}
