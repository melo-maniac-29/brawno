//! Team workouts: friends train together, each on their own phone, and see each other's sets.
//!
//! The requests are under `/v1/teams`. Once in, a phone opens `GET /v1/teams/{team}/socket` as a web
//! socket, with its `Authorization` header, and they talk in JSON text messages: [`FromPhone`] one way,
//! [`FromService`] the other. The first from the phone is `hello`. The text `ping` is answered `pong`.
//!
//! The phone is the truth about its own workout. It sends its whole [`State`] under a number `n` that
//! only grows, so that sending it twice, or an older one, changes nothing, and a lost one is made up by
//! the next. What either side does not know from a newer version, it ignores.

use serde::{Deserialize, Serialize};

use crate::{Code, Person};

/// The version of the messages.
pub const VERSION: u32 = 1;
/// The most people in one session.
pub const GROUP: usize = 8;
/// The most bytes in one message from a phone.
pub const MAX_MESSAGE: usize = 16 * 1024;
/// The most bytes in the plan file a session starts from.
pub const MAX_PLAN: usize = 16 * 1024;
/// The exercise a phone names for one that the others cannot know.
pub const OTHER: &str = "other";

/// A session you are in.
#[derive(Debug, Serialize, Deserialize)]
pub struct Team {
    pub id: String,
    /// Whether you started it.
    pub host: bool,
    /// Only for the host: what others type to join, and a link to a page that opens
    /// `brawno://join/{code}` in the app.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub code: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub link: Option<String>,
    /// It is gone then at the latest.
    pub ends_at: i64,
}

/// `POST /v1/teams/look`, with the body of [`Join`]: what one is asked into, before accepting.
#[derive(Debug, Serialize, Deserialize)]
pub struct Preview {
    pub id: String,
    /// The host's name; empty if their account is gone.
    pub host: String,
    pub plan: Box<fit_plan::Plan>,
}

/// `GET /v1/me/team`.
#[derive(Debug, Serialize, Deserialize)]
pub struct CurrentTeam {
    pub team: Option<Team>,
}

/// `POST /v1/teams/join`: one of the two.
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Join {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub code: Option<String>,
    /// The session of an invitation.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub team: Option<String>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Invite {
    pub team: String,
    pub from: Person,
    pub ends_at: i64,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct State {
    /// Where they are: the exercise's place in the routine, and the set, from 0.
    pub exercise: u32,
    pub set: u32,
    /// When the rest ends, by the service's clock (see `welcome.now`).
    pub rest_until: Option<i64>,
    pub finished: bool,
    /// How many sets the current exercise has, for "set 2 of 3".
    pub of: u32,
    /// What is done at the current place instead, if not what the routine says. As [`Done::swapped`].
    pub doing: Option<String>,
    /// Weights are then dropped by the service: nobody sees them.
    pub hide_weights: bool,
    /// What was done, one entry for each exercise with a done set.
    pub exercises: Vec<Done>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Done {
    /// The exercise's place in the routine.
    pub slot: u32,
    /// What they do there instead, if they swapped: a shipped exercise's id, one of the plan's own,
    /// or [`OTHER`].
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub swapped: Option<String>,
    #[serde(default)]
    pub sets: Vec<Set>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Set {
    pub set: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub weight_g: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reps: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub seconds: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub metres: Option<i64>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Cheer {
    Go,
    Nice,
    Strong,
    #[serde(other)]
    Unknown,
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum FromPhone {
    /// Answered with `welcome`.
    Hello { v: u32 },
    /// Kept and passed on if `n` is above the last one kept.
    Update { n: i64, state: State },
    /// To one member, or to all without `to`. Its own `n`, growing too.
    Cheer {
        n: i64,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        to: Option<String>,
        cheer: Cheer,
    },
    #[serde(other)]
    Unknown,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Member {
    pub id: String,
    pub name: String,
    pub handle: Option<String>,
    /// As [`crate::Profile::avatar`], from their account; no phone says it. Left out when there is none.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub avatar: String,
    /// Whether their phone is connected now.
    pub here: bool,
    /// 0 until their phone has sent a state.
    pub n: i64,
    /// When their phone last said something, in milliseconds by the service's clock.
    pub at: i64,
    pub state: State,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Why {
    Left,
    Removed,
    #[serde(other)]
    Unknown,
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum FromService {
    /// Everything there is: what was missed is in it. Your own entry says which `n` arrived last;
    /// send your state again if yours is newer.
    Welcome {
        v: u32,
        you: String,
        host: Option<String>,
        /// The service's clock, to correct the phone's for `rest_until`.
        now: i64,
        ends_at: i64,
        /// The plan file the session started from, with its one routine.
        plan: Box<fit_plan::Plan>,
        members: Vec<Member>,
    },
    /// Someone came, went away for now, or did something.
    Member {
        member: Member,
    },
    /// Someone is no longer in the session. Also sent to them.
    Gone {
        id: String,
        why: Why,
    },
    Cheer {
        from: String,
        cheer: Cheer,
    },
    /// The session is over and everything about it is deleted.
    Ended,
    /// The last message was not taken.
    Error {
        code: Code,
    },
    #[serde(other)]
    Unknown,
}
