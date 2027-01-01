//! The requests and answers of the online service, under `/v1`. The service and the phone both use
//! these, so they cannot disagree. Times are milliseconds since 1970.
//!
//! Every write by a signed-in account, except signing out and deleting the account, carries a
//! [`WRITE_ID`] header made by the phone: sending the same write again does nothing again.

pub mod coach;
pub mod meet;
pub mod push;
pub mod shown;
pub mod team;

use fit_plan::Place;
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;

/// The header with the phone's id for a write: 16 to 64 letters, digits and hyphens.
pub const WRITE_ID: &str = "Write-Id";
/// Entries in one page of a list.
pub const PAGE: usize = 20;

/// Asked for before signing in, and handed to Google sign-in (`setNonce`), which puts it into the
/// token. It can be used for one sign-in, for ten minutes.
#[derive(Debug, Serialize, Deserialize)]
pub struct Nonce {
    pub nonce: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct SignIn {
    /// From Google sign-in on the phone, holding a [`Nonce`].
    pub id_token: String,
    /// Asked for when the account is new ([`Code::BirthDateNeeded`]).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub born: Option<Born>,
}

/// No more of a birth date than the age rules need.
#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct Born {
    pub year: i32,
    pub month: u8,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Session {
    /// Sent as `Authorization: Bearer <token>`.
    pub token: String,
    pub expires_at: i64,
    pub account_id: String,
}

/// The answer to "I opened the app": whether they are 18 by now.
#[derive(Debug, Serialize, Deserialize)]
pub struct Opened {
    pub adult: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Link {
    /// Always https, and shown as it is, by its host. A name of its own could pass for another
    /// address. A `name` sent here is ignored.
    pub url: String,
}

/// The whole profile: what is left out is emptied.
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct ProfileEdit {
    pub name: String,
    #[serde(default)]
    pub handle: Option<String>,
    #[serde(default)]
    pub line: String,
    #[serde(default)]
    pub town: String,
    #[serde(default)]
    pub links: Vec<Link>,
    /// The one exception to "left out is emptied", as apps from before it do not know it: left out,
    /// it stays; `""` takes it away. Else `a1` and eleven small letters, one for each choice. Which
    /// letters mean what is the app's alone, and one it does not know shows the first.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub avatar: Option<String>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Profile {
    pub id: String,
    pub handle: Option<String>,
    pub name: String,
    pub line: String,
    pub town: String,
    pub links: Vec<Link>,
    /// Whether the signed-in account asking follows this one. Left out when not.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub follows: bool,
    /// Whether this one follows the account asking. With `follows`, they are friends.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub follows_me: bool,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub avatar: String,
    /// The three parts, on the profile alone. Each is there only if the account asking may see it
    /// and it is not out of date. Nothing tells a hidden one from one that is not there.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub year: Option<shown::Year>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lift: Option<shown::Lift>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub week: Option<shown::Week>,
}

/// Your own account.
#[derive(Debug, Serialize, Deserialize)]
pub struct Me {
    #[serde(flatten)]
    pub profile: Profile,
    /// Under 18, the profile is seen by nobody else.
    pub adult: bool,
    /// What the account pays for: `free`.
    pub tier: String,
    /// Grows with every change to the profile.
    pub version: i64,
}

/// Someone in a list.
#[derive(Debug, Serialize, Deserialize)]
pub struct Person {
    pub id: String,
    pub handle: Option<String>,
    pub name: String,
    /// As [`Profile::avatar`]. Left out when there is none, and in the author of a plan.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub avatar: String,
    /// In the list of friends alone: they allow their name on your pictures.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub may_name: bool,
    /// In the list of friends alone: the week they show to friends, unless it is long over.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub week: Option<shown::Week>,
}

/// The answer of `POST /v1/me/friend-code`: what one person shows another to become friends in one step.
/// It is `expiry.mac`, kept nowhere, and works for ten minutes for anyone it is shown to.
#[derive(Debug, Serialize, Deserialize)]
pub struct FriendCode {
    pub code: String,
    /// When it runs out, in milliseconds.
    pub until: i64,
}

/// What `PUT /v1/follows/{account}` may carry. With that account's [`FriendCode`] both become friends at
/// once; without one, or with one that is wrong or old, it is a follow.
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Follow {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub code: Option<String>,
}

/// The answer of `GET /v1/me/counts`.
#[derive(Debug, Serialize, Deserialize)]
pub struct Counts {
    pub following: i64,
    /// Counted no further than 1001.
    pub followers: i64,
    pub blocked: i64,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Page<T> {
    pub items: Vec<T>,
    /// Sent back as `cursor` for the next page. None on the last one.
    pub next: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Status {
    /// The author's first plan, until a person has looked. It opens by its link but is not listed.
    Waiting,
    Listed,
    /// Reported often enough to be taken out until a person has looked.
    Hidden,
    Rejected,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct PlanSummary {
    pub id: String,
    pub title: String,
    pub about: String,
    pub place: Place,
    pub days: i64,
    /// Accounts that train with it and agreed to be counted.
    pub uses: i64,
    pub version: i64,
    pub updated_at: i64,
    pub status: Status,
    pub author: Person,
    /// For lists: `{"week": [0, null, …], "routines": [[[exercise id, seconds of work, of rest]]],
    /// "own": {own exercise id: muscle}}`.
    pub card: Box<RawValue>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct PlanDetail {
    pub summary: PlanSummary,
    /// The plan file, as in docs/plan-format.md.
    pub plan: Box<RawValue>,
}

/// Sent only when the person agrees to be counted.
#[derive(Debug, Serialize, Deserialize)]
pub struct Use {
    pub consent: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum About {
    Plan,
    Profile,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Reason {
    Spam,
    Abuse,
    Danger,
    Other,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Report {
    pub about: About,
    /// The plan's or the account's id.
    pub id: String,
    pub reason: Reason,
    #[serde(default)]
    pub note: String,
}

/// Stable: the phone decides what to show from these.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Code {
    BadRequest,
    BadPlan,
    TooLarge,
    /// The Google token was refused.
    BadToken,
    /// No session, or one that has ended.
    SignedOut,
    BirthDateNeeded,
    TooYoung,
    /// The account was removed and cannot be made again.
    Barred,
    AdultsOnly,
    Forbidden,
    NotFound,
    HandleTaken,
    NameNeeded,
    WriteIdNeeded,
    WriteIdReused,
    /// A fixed limit on how much one account may have.
    TooMany,
    /// Too fast. Try again in a minute.
    RateLimited,
    /// Today's allowance of writes or sign-ins is used up. [`Problem::retry_at`] says when the next
    /// one starts.
    DailyLimit,
    /// A planned workout's day or time is no longer what the request was about.
    Changed,
    Internal,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Error {
    pub error: Problem,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Problem {
    pub code: Code,
    /// For people; may change.
    pub message: String,
    /// Milliseconds since 1970, with [`Code::DailyLimit`].
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub retry_at: Option<i64>,
}
