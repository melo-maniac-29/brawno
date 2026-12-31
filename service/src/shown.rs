//! What a profile shows: the whole state the phone sends, checked and kept. Who sees it is decided
//! in [`crate::may`].
use brawno_api::{
    shown::{Audience, Day, Lift, Part, Shown, Week, Year, DAY_NAME, MAX_BYTES, MONTHS, WEEKS},
    Code,
};
use serde::Deserialize;

use crate::{
    catalog, check,
    reply::{self, Answer, Fail},
    session::{self, Caller},
    store::{self, sql},
    web::{self, Call},
};

/// The stored state. All of it is null before the first.
#[derive(Deserialize, Default)]
struct Row {
    /// Only in `shown_mine.sql`.
    #[serde(default)]
    name: String,
    n: Option<i64>,
    year: Option<String>,
    year_to: Option<String>,
    year_for: Option<i64>,
    lift: Option<String>,
    lift_for: Option<i64>,
    week: Option<String>,
    week_of: Option<String>,
    week_for: Option<i64>,
    may_name: Option<i64>,
}

pub fn audience(stored: Option<i64>) -> Audience {
    match stored {
        Some(1) => Audience::Friends,
        Some(2) => Audience::Anyone,
        _ => Audience::Nobody,
    }
}

pub fn year(weeks: Option<String>, to: Option<String>) -> Option<Year> {
    Some(Year {
        weeks: weeks?,
        to: to?,
    })
}

pub fn lift(stored: Option<String>) -> Option<Lift> {
    serde_json::from_str(&stored?).ok()
}

pub fn week(days: Option<String>, of: Option<String>) -> Option<Week> {
    Some(Week {
        days: serde_json::from_str(&days?).ok()?,
        of: of?,
    })
}

impl Row {
    fn shown(self) -> Shown {
        Shown {
            n: self.n.unwrap_or(0),
            year: Part {
                audience: audience(self.year_for),
                data: year(self.year, self.year_to),
            },
            lift: Part {
                audience: audience(self.lift_for),
                data: lift(self.lift),
            },
            week: Part {
                audience: audience(self.week_for),
                data: week(self.week, self.week_of),
            },
            may_name: self.may_name == Some(1),
        }
    }
}

async fn adult(call: &Call) -> Answer<Caller> {
    let caller = session::required(call).await?;
    if !caller.adult {
        return Err(Fail::new(Code::AdultsOnly));
    }
    Ok(caller)
}

async fn stored(call: &Call, account: &str) -> Answer<Row> {
    let query = include_str!("queries/shown_mine.sql");
    let row = store::one::<Row>(sql!(&call.db, query, account)?).await?;
    row.ok_or_else(|| Fail::new(Code::SignedOut))
}

pub async fn get(call: &mut Call) -> Answer {
    let caller = adult(call).await?;
    reply::private(&stored(call, &caller.id).await?.shown())
}

/// The whole state at once, so sending it again changes nothing and no `Write-Id` is kept. One that
/// is not newer than what is stored can only take away.
pub async fn put(call: &mut Call) -> Answer {
    let caller = adult(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let asked: Shown = web::parse(&call.body(MAX_BYTES).await?)?;
    checked(&asked, call.now)?;
    let now = stored(call, &caller.id).await?;
    if now.name.is_empty() {
        return Err(Fail::new(Code::NameNeeded));
    }
    let now = now.shown();
    let narrows = asked.year.audience < now.year.audience
        || asked.lift.audience < now.lift.audience
        || asked.week.audience < now.week.audience
        || (now.may_name && !asked.may_name);
    let mut whole = asked.n > now.n;
    if !whole && !narrows {
        return reply::private(&now);
    }
    // What takes away is never stopped by the day's limit: past it, only that is done.
    match call.count_write(&caller.id).await {
        Err(fail) if fail.code == Code::DailyLimit && narrows => whole = false,
        counted => counted?,
    }
    let json = |value: serde_json::Result<String>| value.map_err(Fail::internal);
    let (year, year_to) = asked.year.data.map(|y| (y.weeks, y.to)).unzip();
    let lift = asked
        .lift
        .data
        .map(|l| json(serde_json::to_string(&l)))
        .transpose()?;
    let week_of = asked.week.data.as_ref().map(|w| w.of.clone());
    let week = asked
        .week
        .data
        .map(|w| json(serde_json::to_string(&w.days)))
        .transpose()?;
    let query = include_str!("queries/shown_put.sql");
    let statement = sql!(
        &call.db,
        query,
        caller.id,
        asked.n,
        asked.year.audience as i64,
        year,
        year_to,
        asked.lift.audience as i64,
        lift,
        asked.week.audience as i64,
        week,
        week_of,
        i64::from(asked.may_name),
        i64::from(whole)
    )?;
    let kept = store::one::<Row>(statement).await?;
    let kept = kept.ok_or_else(|| Fail::internal("nothing was kept"))?;
    reply::private(&kept.shown())
}

/// A Monday that exists, as days since 1970.
fn monday(text: &str) -> Option<i64> {
    // 1970 began on a Thursday.
    check::date(text).filter(|day| (day + 3) % 7 == 0)
}

fn checked(asked: &Shown, now: i64) -> Answer<()> {
    let bad = |what: &str| Fail::saying(Code::BadRequest, format!("The {what} is not valid"));
    if !(1..=crate::coach::MOST_EXACT).contains(&asked.n) {
        return Err(bad("number"));
    }
    // The date where it is latest, 14 hours ahead: no phone's week or month is past it.
    let latest = (now + 14 * 3_600_000) / 86_400_000;
    let nobody = |audience, data: bool| audience == Audience::Nobody && data;
    if nobody(asked.year.audience, asked.year.data.is_some())
        || nobody(asked.lift.audience, asked.lift.data.is_some())
        || nobody(asked.week.audience, asked.week.data.is_some())
        || asked.week.audience == Audience::Anyone
    {
        return Err(bad("choice of who sees it"));
    }
    if let Some(data) = &asked.year.data {
        year_checked(data, latest).ok_or_else(|| bad("year"))?;
    }
    if let Some(data) = &asked.lift.data {
        lift_checked(data, latest).ok_or_else(|| bad("exercise"))?;
    }
    if let Some(data) = &asked.week.data {
        week_checked(data, latest).ok_or_else(|| bad("week"))?;
    }
    Ok(())
}

/// Only weeks that are over.
fn year_checked(year: &Year, latest: i64) -> Option<()> {
    let weeks = year.weeks.trim_start_matches('-');
    let ok = year.weeks.len() == WEEKS
        && !weeks.is_empty()
        && weeks.bytes().all(|b| b.is_ascii_digit())
        && monday(&year.to)? + 7 <= latest;
    ok.then_some(())
}

fn lift_checked(lift: &Lift, latest: i64) -> Option<()> {
    let first = month(&lift.from)?;
    let last = first + i64::try_from(lift.weights.len()).ok()? - 1;
    let weight = |w: &Option<u32>| w.is_none_or(|g| (1..=2_000_000).contains(&g));
    let ok = (1..=MONTHS).contains(&lift.weights.len())
        && lift.weights.first()?.is_some()
        && lift.weights.last()?.is_some()
        && lift.weights.iter().all(weight)
        && (1..=1000).contains(&lift.reps)
        && catalog::is_timed(&lift.exercise) == Some(false)
        // The last month has begun somewhere.
        && month_start(last) <= latest;
    ok.then_some(())
}

/// `YYYY-MM` as months since year 0.
fn month(text: &str) -> Option<i64> {
    check::date(&format!("{text}-01"))?;
    let (year, month) = text.split_once('-')?;
    Some(year.parse::<i64>().ok()? * 12 + month.parse::<i64>().ok()? - 1)
}

/// The first day of a month, as days since 1970.
fn month_start(month: i64) -> i64 {
    let text = format!("{:04}-{:02}-01", month / 12, month % 12 + 1);
    check::date(&text).unwrap_or(0)
}

fn week_checked(week: &Week, latest: i64) -> Option<()> {
    let day = |day: &Day| {
        let mut name = day.name.clone();
        let fine = fit_plan::text(&mut name, "name", DAY_NAME).is_ok();
        let short = day.name.len() <= DAY_NAME;
        fine && short && !name.is_empty() && !name.contains('\n') && day.done <= 9
    };
    let ok =
        week.days.len() == 7 && week.days.iter().flatten().all(day) && monday(&week.of)? <= latest;
    ok.then_some(())
}
