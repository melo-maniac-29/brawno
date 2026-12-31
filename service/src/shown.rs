//! What a profile shows: the whole state the phone sends, checked and kept. Who sees it is decided
//! in [`crate::may`].
use brawno_api::{
    shown::{
        Audience, Day, Lift, Part, Shown, ShownEdit, Week, Year, DAY_NAME, MAX_BYTES, MONTHS, WEEKS,
    },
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

const MOST_N: i64 = 1_000_000_000;

pub async fn get(call: &mut Call) -> Answer {
    let caller = adult(call).await?;
    reply::private(&stored(call, &caller.id).await?.shown())
}

/// Each part that is sent is the whole of it, so sending it again shows nothing else and no `Write-Id`
/// is kept. A request that is not newer than what is stored can only take away. One that says
/// "nobody" or `may_name` false raises `n` even where that was so already, so that a choice still
/// waiting on another phone, made before it, is refused.
pub async fn put(call: &mut Call) -> Answer {
    let caller = adult(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let mut asked: ShownEdit = web::parse(&call.body(MAX_BYTES).await?)?;
    checked(&mut asked, call.now)?;
    let now = stored(call, &caller.id).await?;
    if now.name.is_empty() {
        return Err(Fail::new(Code::NameNeeded));
    }
    let now = now.shown();
    // No phone counts this far, and one huge number must not use up those left to count. What
    // counts on from the stored one is taken all the same: nobody is ever locked out of "nobody".
    if asked.n > MOST_N.max(now.n + 1) {
        return Err(Fail::saying(Code::BadRequest, "The number is not valid"));
    }
    fn narrower<T>(asked: &Option<Part<T>>, now: &Part<T>) -> bool {
        asked.as_ref().is_some_and(|a| a.audience < now.audience)
    }
    let narrows = narrower(&asked.year, &now.year)
        || narrower(&asked.lift, &now.lift)
        || narrower(&asked.week, &now.week)
        || (now.may_name && asked.may_name == Some(false));
    fn nobody<T>(asked: &Option<Part<T>>) -> bool {
        asked
            .as_ref()
            .is_some_and(|a| a.audience == Audience::Nobody)
    }
    let takes = nobody(&asked.year)
        || nobody(&asked.lift)
        || nobody(&asked.week)
        || asked.may_name == Some(false);
    let mut whole = asked.n > now.n;
    if !whole && !narrows && !takes {
        return reply::private(&now);
    }
    // What takes away is never stopped by the day's limit: past it, only that is done.
    match call.count_write(&caller.id).await {
        Err(fail) if fail.code == Code::DailyLimit && narrows => whole = false,
        // Late and with nothing to take: the answer is what is stored.
        Err(fail) if fail.code == Code::DailyLimit && !whole => return reply::private(&now),
        counted => counted?,
    }
    let json = |value: serde_json::Result<String>| value.map_err(Fail::internal);
    // None: the part was left out.
    fn split<T>(part: Option<Part<T>>) -> (Option<i64>, Option<T>) {
        match part {
            Some(p) => (Some(p.audience as i64), p.data),
            None => (None, None),
        }
    }
    let (year_for, year) = split(asked.year);
    let (year, year_to) = year.map(|y| (y.weeks, y.to)).unzip();
    let (lift_for, lift) = split(asked.lift);
    let lift = lift.map(|l| json(serde_json::to_string(&l))).transpose()?;
    let (week_for, week) = split(asked.week);
    let week_of = week.as_ref().map(|w| w.of.clone());
    let week = week
        .map(|w| json(serde_json::to_string(&w.days)))
        .transpose()?;
    let query = include_str!("queries/shown_put.sql");
    let statement = sql!(
        &call.db,
        query,
        caller.id,
        asked.n,
        year_for,
        year,
        year_to,
        lift_for,
        lift,
        week_for,
        week,
        week_of,
        asked.may_name.map(i64::from),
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

fn checked(asked: &mut ShownEdit, now: i64) -> Answer<()> {
    let bad = |what: &str| Fail::saying(Code::BadRequest, format!("The {what} is not valid"));
    // How far is too far is known only beside what is stored.
    if asked.n < 1 {
        return Err(bad("number"));
    }
    // The date where it is latest, 14 hours ahead: no phone's week or month is past it.
    let latest = (now + 14 * 3_600_000) / 86_400_000;
    fn for_nobody<T>(part: &Option<Part<T>>) -> bool {
        part.as_ref()
            .is_some_and(|p| p.audience == Audience::Nobody && p.data.is_some())
    }
    let week_for_anyone = asked
        .week
        .as_ref()
        .is_some_and(|w| w.audience == Audience::Anyone);
    if for_nobody(&asked.year)
        || for_nobody(&asked.lift)
        || for_nobody(&asked.week)
        || week_for_anyone
    {
        return Err(bad("choice of who sees it"));
    }
    if let Some(data) = asked.year.as_ref().and_then(|p| p.data.as_ref()) {
        year_checked(data, latest).ok_or_else(|| bad("year"))?;
    }
    if let Some(data) = asked.lift.as_ref().and_then(|p| p.data.as_ref()) {
        lift_checked(data, latest).ok_or_else(|| bad("exercise"))?;
    }
    if let Some(data) = asked.week.as_mut().and_then(|p| p.data.as_mut()) {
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
    // Past the year 9999 there is no date: that month is to come.
    check::date(&text).unwrap_or(i64::MAX)
}

/// Also cuts the spaces around each day's name.
fn week_checked(week: &mut Week, latest: i64) -> Option<()> {
    let day = |day: &mut Day| {
        let fine = fit_plan::text(&mut day.name, "name", DAY_NAME).is_ok();
        // As JSON writes it, without its two quotation marks.
        let long = serde_json::to_string(&day.name).map_or(true, |j| j.len() - 2 > DAY_NAME);
        fine && !long && !day.name.is_empty() && !day.name.contains('\n') && day.done <= 9
    };
    let ok = week.days.len() == 7
        && week.days.iter_mut().flatten().all(day)
        && monday(&week.of)? <= latest;
    ok.then_some(())
}
