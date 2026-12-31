//! Messages through Google. A message holds a [`Kind`] and nothing else: `{"kind": "asked"}`. No
//! name, date, workout or id. The phone asks for the rest itself and makes the words.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    /// Someone asks you to train.
    Asked,
    /// Someone answered what you planned.
    Answered,
    /// Another day, time or workout.
    Changed,
    Cancelled,
    /// The team workout of a planned one has begun.
    Started,
    /// Your trainer changed your plan.
    Trainer,
}

impl Kind {
    pub const ALL: [Kind; 6] = [
        Kind::Asked,
        Kind::Answered,
        Kind::Changed,
        Kind::Cancelled,
        Kind::Started,
        Kind::Trainer,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Kind::Asked => "asked",
            Kind::Answered => "answered",
            Kind::Changed => "changed",
            Kind::Cancelled => "cancelled",
            Kind::Started => "started",
            Kind::Trainer => "trainer",
        }
    }
}

/// `PUT /v1/me/push/{address}`.
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Register {
    /// The kinds this phone wants; all of them if left out.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kinds: Option<Vec<Kind>>,
}
