//! Answers. An error is always `{"error":{"code","message"}}`.
use brawno_api::{Code, Error, Problem};
use serde::Serialize;
use worker::{console_error, Response};

pub type Answer<T = Response> = Result<T, Fail>;

#[derive(Debug)]
pub struct Fail {
    pub code: Code,
    message: String,
    retry_at: Option<i64>,
    /// For the log only. Never holds anything a caller sent.
    cause: String,
}

impl Fail {
    pub fn new(code: Code) -> Self {
        let message = match code {
            Code::BadRequest => "The request is not valid",
            Code::BadPlan => "This plan is not valid",
            Code::TooLarge => "This is too large",
            Code::BadToken => "Google sign-in was not accepted",
            Code::SignedOut => "Sign in again",
            Code::BirthDateNeeded => "Say when you were born",
            Code::TooYoung => "You need to be 16 to have an account",
            Code::AdultsOnly => "You need to be 18 for this",
            Code::Barred => "This account was removed",
            Code::Forbidden => "You cannot do this",
            Code::NotFound => "There is nothing here",
            Code::HandleTaken => "Someone else has this handle",
            Code::NameNeeded => "Choose a name first",
            Code::WriteIdNeeded => "The Write-Id header is missing or not valid",
            Code::WriteIdReused => "This Write-Id was used for something else",
            Code::TooMany => "You have reached the most there can be",
            Code::RateLimited => "Too fast. Try again in a minute",
            Code::DailyLimit => "That is all for today",
            Code::Changed => "The day or time has changed. Look again",
            Code::Internal => "Something went wrong",
        };
        Fail {
            code,
            message: message.to_string(),
            retry_at: None,
            cause: String::new(),
        }
    }

    pub fn saying(code: Code, message: impl Into<String>) -> Self {
        Fail {
            message: message.into(),
            ..Fail::new(code)
        }
    }

    /// Today's allowance is used up; `retry_at` is when it starts again.
    pub fn daily_limit(retry_at: i64) -> Self {
        Fail {
            retry_at: Some(retry_at),
            ..Fail::new(Code::DailyLimit)
        }
    }

    pub fn internal(cause: impl ToString) -> Self {
        Fail {
            cause: cause.to_string(),
            ..Fail::new(Code::Internal)
        }
    }

    /// Whether the database refused because this column must be unique.
    pub fn is_taken(&self, column: &str) -> bool {
        self.cause.contains("UNIQUE constraint failed") && self.cause.contains(column)
    }

    fn status(&self) -> u16 {
        match self.code {
            Code::BadRequest | Code::BadPlan | Code::WriteIdNeeded => 400,
            Code::BadToken | Code::SignedOut => 401,
            Code::TooYoung | Code::Barred | Code::AdultsOnly | Code::Forbidden => 403,
            Code::NotFound => 404,
            Code::BirthDateNeeded | Code::HandleTaken | Code::NameNeeded => 409,
            Code::WriteIdReused | Code::TooMany | Code::Changed => 409,
            Code::TooLarge => 413,
            Code::RateLimited | Code::DailyLimit => 429,
            Code::Internal => 500,
        }
    }

    pub fn log(&self, name: &str) {
        // An error about a row can quote what is in it: only what comes before a quote is logged.
        let cause = self.cause.split(['"', '`']).next().unwrap_or_default();
        console_error!("{name}: {cause}");
    }

    pub fn respond(self, name: &str) -> worker::Result<Response> {
        if self.code == Code::Internal {
            self.log(name);
        }
        let status = self.status();
        let body = Error {
            error: Problem {
                code: self.code,
                message: self.message,
                retry_at: self.retry_at,
            },
        };
        Ok(Response::from_json(&body)?.with_status(status))
    }
}

impl From<worker::Error> for Fail {
    fn from(e: worker::Error) -> Self {
        let cause = e.to_string();
        // Raised by the limit triggers (migrations/).
        if cause.contains("limit reached") {
            return Fail::new(Code::TooMany);
        }
        if let Some(at) = full(&cause, worker::Date::now().as_millis() as i64) {
            return Fail::daily_limit(at);
        }
        Fail::internal(cause)
    }
}

/// When the database takes reads and writes again, if `cause` says that the free plan's day is used
/// up: D1's or the objects'. Otherwise a phone would take it for a fault, and give up in the end.
fn full(cause: &str, now: i64) -> Option<i64> {
    let day = 86_400_000;
    let cause = cause.to_lowercase();
    let used_up = (cause.contains("d1") && cause.contains("daily") && cause.contains("limit"))
        || (cause.contains("exceeded") && cause.contains("durable objects free tier"));
    used_up.then(|| (now / day + 1) * day)
}

pub fn json<T: Serialize>(value: &T) -> Answer {
    Ok(Response::from_json(value)?)
}

/// For one account's eyes: nothing on the way may keep it for another.
pub fn private<T: Serialize>(value: &T) -> Answer {
    let response = Response::from_json(value)?;
    response
        .headers()
        .set("Cache-Control", "private, no-store")?;
    Ok(response)
}

/// An answer that is JSON already.
pub fn text(json: String) -> Answer {
    let response = Response::ok(json)?;
    response.headers().set("Content-Type", "application/json")?;
    Ok(response)
}

pub fn page(status: u16, html: String) -> Answer {
    let response = Response::from_html(html)?.with_status(status);
    response
        .headers()
        .set("Content-Security-Policy", crate::page::POLICY)?;
    Ok(response)
}

pub fn done() -> Answer {
    Ok(Response::empty()?.with_status(204))
}

impl From<crate::may::No> for Fail {
    fn from(no: crate::may::No) -> Self {
        use crate::may::No;
        Fail::new(match no {
            No::SignIn => Code::SignedOut,
            No::NotFound => Code::NotFound,
            No::Forbidden => Code::Forbidden,
            No::AdultsOnly => Code::AdultsOnly,
            No::Full => Code::TooMany,
        })
    }
}

#[cfg(test)]
mod full_tests {
    #[test]
    fn reads_and_the_objects_out_for_the_day_are_the_same() {
        let day = 86_400_000;
        for cause in [
            "D1_ERROR: Your account has exceeded D1's free tier daily row read limit.",
            "D1_ERROR: Your account has reached its daily D1 Free tier row read limit",
            "Exceeded allowed rows written in Durable Objects free tier.",
        ] {
            assert_eq!(super::full(cause, 5 * day + 7), Some(6 * day), "{cause}");
        }
        assert_eq!(
            super::full("D1_ERROR: exceeded CPU time limit", 5 * day),
            None
        );
    }

    #[test]
    fn a_database_out_of_writes_is_a_daily_limit_until_midnight_utc() {
        let day = 86_400_000;
        let cause = "D1_ERROR: Your account has exceeded D1's free tier daily row write limit.";
        assert_eq!(super::full(cause, 5 * day + 7), Some(6 * day));
        assert_eq!(super::full("D1_ERROR: no such table", 5 * day), None);
    }
}
