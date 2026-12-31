//! Planned workouts: a team workout with a day. Starting one makes an ordinary team workout
//! ([`crate::team`]); nothing done in it is kept here.
//!
//! Whoever may not have an answer gets `not_found`, the same for a block, no room, over, cancelled
//! and never there.
use std::collections::HashMap;

use brawno_api::{
    meet::{
        Answer as Said, Asked, Change, Date, Detail, Inbox, Look, Meet, Preview, Reply, Start,
        DATES, PEOPLE,
    },
    push::Kind,
    team::MAX_PLAN,
    Code, Person,
};
use serde::Deserialize;
use serde_json::value::RawValue;
use worker::D1PreparedStatement;

use crate::{
    check,
    may::{may, About, Action},
    push,
    reply::{self, Answer, Fail},
    session::{self, Caller},
    store::{self, sql, Write},
    team::{self, who},
    web::{self, Call},
};

const HOUR_MS: i64 = 3_600_000;
/// How long after its moment a date can still be started. After that it is over.
const OVER_MS: i64 = 6 * HOUR_MS;
/// How long before.
const EARLY_MS: i64 = 24 * HOUR_MS;
const AHEAD_MS: i64 = 366 * 24 * HOUR_MS;
/// How far ahead a date can be that a phone with a fast clock takes for passed.
const FAST_MS: i64 = HOUR_MS;
/// One more letter than a team workout's, so that a code says what it is.
const CODE: usize = 9;
/// The most given in one inbox: 20 one hosts, and as many that others planned.
const INBOX: usize = 40;

#[derive(Deserialize)]
struct Row {
    id: String,
    host_id: String,
    handle: Option<String>,
    name: String,
    avatar: String,
    code: String,
    starts: String,
    last_start: i64,
    every: i64,
    version: i64,
    plan_version: i64,
    title: Option<String>,
    /// Only where one is read, and '' once cancelled.
    #[serde(default)]
    plan: String,
    #[serde(default)]
    cancelled_at: Option<i64>,
}

impl Row {
    fn dates(&self) -> Answer<Vec<Date>> {
        serde_json::from_str(&self.starts).map_err(Fail::internal)
    }

    /// Cancelled, or past its last date.
    fn gone(&self, now: i64) -> bool {
        self.cancelled_at.is_some() || self.last_start <= now - OVER_MS
    }

    fn host(&self) -> Person {
        person(&self.host_id, &self.handle, &self.name, &self.avatar)
    }

    fn file(&self) -> Answer<Box<RawValue>> {
        RawValue::from_string(self.plan.clone()).map_err(Fail::internal)
    }
}

fn person(id: &str, handle: &Option<String>, name: &str, avatar: &str) -> Person {
    Person {
        id: id.to_string(),
        handle: handle.clone(),
        name: name.to_string(),
        avatar: avatar.to_string(),
        may_name: false,
        week: None,
    }
}

async fn read(call: &Call, column: &str, value: &str) -> Answer<Option<Row>> {
    let query = format!(
        "SELECT m.id, m.host_id, a.handle, a.name, a.avatar, m.code, m.starts, m.last_start, m.every,
           m.version, m.plan_version, json_extract(nullif(m.plan, ''), '$.title') AS title, m.plan, m.cancelled_at
         FROM meets m JOIN accounts a ON a.id = m.host_id WHERE m.{column} = ?1"
    );
    store::one(sql!(&call.db, &query, value)?).await
}

/// The one asked for, if it is still there for anyone.
async fn live(call: &Call, column: &str, value: &str) -> Answer<Row> {
    let row = read(call, column, value).await?;
    row.filter(|row| !row.gone(call.now))
        .ok_or_else(|| Fail::new(Code::NotFound))
}

/// Where the caller stands with one.
#[derive(Deserialize)]
struct Standing {
    asked: i64,
    people: i64,
    blocked: i64,
}

async fn standing(call: &Call, meet: &Row, me: &str) -> Answer<Standing> {
    let query = "SELECT
        EXISTS (SELECT 1 FROM meet_people WHERE meet_id = ?1 AND account_id = ?2) AS asked,
        (SELECT count(*) FROM meet_people WHERE meet_id = ?1) AS people,
        EXISTS (SELECT 1 FROM blocks WHERE account_id = ?2 AND other_id = ?3)
          OR EXISTS (SELECT 1 FROM blocks WHERE account_id = ?3 AND other_id = ?2) AS blocked";
    let found = store::one(sql!(&call.db, query, meet.id, me, meet.host_id)?).await?;
    found.ok_or_else(|| Fail::internal("no standing"))
}

/// `by_code`: the caller holds its code, which lets them in while there is room.
fn let_in(
    caller: &Caller,
    meet: &Row,
    standing: &Standing,
    by_code: bool,
    action: Action,
) -> Answer<()> {
    let about = About::Meet {
        host: meet.host_id == caller.id,
        asked: standing.asked != 0,
        code: by_code && standing.people < PEOPLE as i64 - 1,
        blocked: standing.blocked != 0,
    };
    Ok(may(Some(&who(caller)), action, about)?)
}

/// Planned workouts are for adults with a name. Asked first, so that the answer says nothing about
/// what was asked for.
async fn adult(call: &Call) -> Answer<Caller> {
    let caller = session::required(call).await?;
    may(Some(&who(&caller)), Action::Plan, About::NewMeet)?;
    Ok(caller)
}

#[derive(Deserialize)]
struct There {
    meet_id: String,
    start: i64,
    account_id: String,
}

#[derive(Deserialize)]
struct Guest {
    meet_id: String,
    id: String,
    handle: Option<String>,
    name: String,
    avatar: String,
    answer: Said,
    skipped: String,
}

/// The rows as `me` sees them, with who is asked to each.
async fn shown(call: &Call, me: &str, rows: Vec<Row>) -> Answer<Vec<Meet>> {
    let ids: Vec<&str> = rows.iter().map(|r| r.id.as_str()).collect();
    let ids = serde_json::to_string(&ids).map_err(Fail::internal)?;
    let query = "SELECT s.meet_id, s.start, m.account_id FROM meet_starts s
        JOIN teams t ON t.id = s.team_id AND t.ends_at > ?2 JOIN team_members m ON m.team_id = t.id
        WHERE s.meet_id IN (SELECT value FROM json_each(?1))";
    let there: Vec<There> = store::all(sql!(&call.db, query, ids, call.now)?).await?;
    let query = include_str!("queries/meet_people.sql");
    let mut people: HashMap<String, Vec<Guest>> = HashMap::new();
    for guest in store::all::<Guest>(sql!(&call.db, query, ids, me)?).await? {
        people.entry(guest.meet_id.clone()).or_default().push(guest);
    }
    rows.into_iter()
        .map(|row| {
            let host = row.host_id == me;
            let asked = people.remove(&row.id).unwrap_or_default();
            let people: Vec<Asked> = asked
                .into_iter()
                .map(|g| {
                    Ok(Asked {
                        person: person(&g.id, &g.handle, &g.name, &g.avatar),
                        // Whether someone has looked is for who asked them.
                        answer: match g.answer {
                            Said::New if !host && g.id != me => Said::Seen,
                            answer => answer,
                        },
                        skipped: serde_json::from_str(&g.skipped).map_err(Fail::internal)?,
                    })
                })
                .collect::<Answer<Vec<_>>>()?;
            // Only those the caller is shown anyway.
            let started = there
                .iter()
                .filter(|t| {
                    t.meet_id == row.id
                        && (t.account_id == row.host_id
                            || people.iter().any(|p| p.person.id == t.account_id))
                })
                .map(|t| (t.start, t.account_id.clone()))
                .collect();
            Ok(Meet {
                started,
                host: row.host(),
                starts: row.dates()?,
                code: host.then_some(row.code),
                id: row.id,
                last_start: row.last_start,
                every: row.every != 0,
                version: row.version,
                plan_version: row.plan_version,
                title: row.title.unwrap_or_default(),
                people,
            })
        })
        .collect()
}

async fn one(call: &Call, me: &str, row: Row) -> Answer<Meet> {
    let meet = shown(call, me, vec![row]).await?.pop();
    meet.ok_or_else(|| Fail::internal("a planned workout is not there"))
}

/// The whole of one, for who is in it.
async fn detail(call: &Call, caller: &Caller, row: Row) -> Answer<Detail> {
    let plan = row.file()?;
    Ok(Detail {
        meet: one(call, &caller.id, row).await?,
        plan,
    })
}

async fn mine(call: &Call, caller: &Caller, id: &str) -> Answer<(Row, Standing)> {
    let meet = live(call, "id", id).await?;
    let standing = standing(call, &meet, &caller.id).await?;
    let_in(caller, &meet, &standing, false, Action::See)?;
    Ok((meet, standing))
}

pub async fn inbox(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    // Under 18 there are none.
    let rows: Vec<Row> = if caller.adult {
        let query = include_str!("queries/my_meets.sql");
        store::all(sql!(&call.db, query, caller.id, call.now - OVER_MS)?).await?
    } else {
        Vec::new()
    };
    let more = rows.len() > INBOX;
    let mut meets = shown(call, &caller.id, rows.into_iter().take(INBOX).collect()).await?;
    meets.sort_by(|a, b| {
        (a.starts.first().map(|d| d.0), &a.id).cmp(&(b.starts.first().map(|d| d.0), &b.id))
    });
    reply::private(&Inbox {
        now: call.now,
        meets,
        more,
    })
}

pub async fn get(call: &mut Call, id: &str) -> Answer {
    let caller = adult(call).await?;
    let (meet, _) = mine(call, &caller, id).await?;
    let mut detail = detail(call, &caller, meet).await?;
    let own = detail
        .meet
        .people
        .iter_mut()
        .find(|p| p.person.id == caller.id && p.answer == Said::New);
    if let Some(own) = own {
        own.answer = Said::Seen;
        let query = "UPDATE meet_people SET answer = 'seen' WHERE meet_id = ?1 AND account_id = ?2 AND answer = 'new'";
        sql!(&call.db, query, id, caller.id)?.run().await?;
    }
    reply::private(&detail)
}

/// The dates as they may be: in order, one unless it is every week, and nowhere absurd.
fn check_dates(starts: &[Date], every: bool, now: i64) -> Answer<i64> {
    let bad = |why: &str| Fail::saying(Code::BadRequest, why);
    if starts.is_empty() || starts.len() > DATES || (!every && starts.len() != 1) {
        return Err(bad("One date, or up to 8 of one that is every week"));
    }
    if !starts.windows(2).all(|w| w[0].0 < w[1].0)
        || !starts.iter().all(|d| (-12 * 60..=14 * 60).contains(&d.1))
    {
        return Err(bad("The dates are not valid"));
    }
    let last = starts.last().map_or(0, |d| d.0);
    if last <= now - OVER_MS {
        return Err(bad("That time is over"));
    }
    if last > now + AHEAD_MS {
        return Err(bad("That is more than a year ahead"));
    }
    Ok(last)
}

/// Whether a day or time is another than the one people answered to. Later dates of one that is every
/// week are not, and nor is leaving out one that has passed.
fn moved(old: &Row, starts: &[Date], every: bool, now: i64) -> Answer<bool> {
    let before: Vec<i64> = old.dates()?.iter().map(|d| d.0).collect();
    let after: Vec<i64> = starts.iter().map(|d| d.0).collect();
    Ok(if (old.every != 0) != every {
        true
    } else if !every {
        before != after
    } else {
        after
            .iter()
            .any(|t| *t <= old.last_start && !before.contains(t))
            || before.iter().any(|t| *t > now && !after.contains(t))
    })
}

/// The dates sent of a weekly one, with those before them put back that the phone left out as passed
/// although they are about to be or have only just been.
fn kept(old: &Row, sent: &[Date], now: i64) -> Answer<Vec<Date>> {
    let before = old.dates()?;
    let has = |list: &[Date], t: i64| list.iter().any(|d| d.0 == t);
    // Another time for one of them is a change, and then what was sent is meant.
    if sent
        .iter()
        .any(|d| d.0 <= old.last_start && !has(&before, d.0))
    {
        return Ok(sent.to_vec());
    }
    let first = sent.first().map_or(0, |d| d.0);
    let near = |t: i64| t > now - OVER_MS && t <= now + FAST_MS;
    let mut all: Vec<Date> = before
        .iter()
        .filter(|d| d.0 < first && near(d.0))
        .chain(sent)
        .copied()
        .collect();
    // The last goes again with the next change.
    all.truncate(DATES);
    Ok(all)
}

/// The dates with the one at `from` at the time `sent` has beside them, and the old and new moment.
fn shift(old: &Row, sent: &[Date], every: bool, from: i64, now: i64) -> Answer<(Vec<Date>, i64)> {
    let mut dates = old.dates()?;
    let new: Vec<&Date> = sent
        .iter()
        .filter(|d| !dates.iter().any(|b| b.0 == d.0))
        .collect();
    let ahead = |t: i64| t > now && t < old.last_start;
    match new[..] {
        [&to]
            if every
                && old.every != 0
                && ahead(from)
                && ahead(to.0)
                && dates.iter().any(|d| d.0 == from) =>
        {
            dates.retain(|d| d.0 != from);
            dates.push(to);
            dates.sort_by_key(|d| d.0);
            Ok((dates, to.0))
        }
        _ => Err(Fail::saying(
            Code::BadRequest,
            "Only one date before the last can be moved, to before the last",
        )),
    }
}

/// Takes the write's note out again if the statement before it did nothing, so that the same write is
/// refused again when sent again. Run right after that statement, in its transaction.
fn unless_done(call: &Call, write: &Write) -> Answer<D1PreparedStatement> {
    let query = "DELETE FROM writes WHERE account_id = ?1 AND id = ?2 AND changes() = 0";
    Ok(sql!(&call.db, query, write.account, write.id)?)
}

fn ids(list: &[String], me: &str) -> Answer<()> {
    let distinct = list.iter().collect::<std::collections::HashSet<_>>().len() == list.len();
    if list.len() >= PEOPLE || !distinct || !list.iter().all(|id| check::id(id) && id != me) {
        return Err(Fail::saying(Code::BadRequest, "Up to 7 others, each once"));
    }
    Ok(())
}

fn json<T: serde::Serialize>(value: &T) -> Answer<String> {
    serde_json::to_string(value).map_err(Fail::internal)
}

/// Makes one, or changes it.
pub async fn change(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(MAX_PLAN + 2048).await?;
    let write = call.write(&caller, &body).await?;
    if write.done {
        let (meet, _) = mine(call, &caller, id).await?;
        return reply::private(&detail(call, &caller, meet).await?);
    }
    may(Some(&who(&caller)), Action::Plan, About::NewMeet)?;
    team::has_name(call, &caller.id).await?;
    if !check::id(id) {
        return Err(Fail::saying(
            Code::BadRequest,
            "An id is 32 hexadecimal digits",
        ));
    }
    let asked: Change = web::parse(&body)?;
    ids(&asked.people, &caller.id)?;
    ids(&asked.remove, &caller.id)?;

    let old = read(call, "id", id).await?;
    let mut present: Vec<String> = Vec::new();
    // Who said they do not come is not told of another workout.
    let mut refused: Vec<String> = Vec::new();
    match &old {
        Some(old) => {
            let standing = standing(call, old, &caller.id).await?;
            if old.gone(call.now) {
                return Err(Fail::new(Code::NotFound));
            }
            let_in(&caller, old, &standing, false, Action::Run)?;
            match (asked.version, asked.plan_version) {
                // Made already.
                (None, _) => {
                    let meet = live(call, "id", id).await?;
                    return reply::private(&detail(call, &caller, meet).await?);
                }
                (Some(_), None) => {
                    let why = "A change says which workout it changes";
                    return Err(Fail::saying(Code::BadRequest, why));
                }
                (Some(version), Some(plan)) => {
                    if (version, plan) != (old.version, old.plan_version) {
                        return Err(Fail::new(Code::Changed));
                    }
                }
            }
            #[derive(Deserialize)]
            struct Id {
                account_id: String,
                answer: Said,
            }
            let query = "SELECT account_id, answer FROM meet_people WHERE meet_id = ?1";
            let rows: Vec<Id> = store::all(sql!(&call.db, query, id)?).await?;
            for row in rows {
                if row.answer == Said::No {
                    refused.push(row.account_id.clone());
                }
                present.push(row.account_id);
            }
        }
        None if asked.version.is_some() => return Err(Fail::new(Code::NotFound)),
        None => {}
    }

    let last = check_dates(&asked.starts, asked.every, call.now)?;
    if asked.plan.get().len() > MAX_PLAN {
        return Err(Fail::new(Code::TooLarge));
    }
    let plan = json(&team::one_workout(asked.plan.get().as_bytes())?)?;
    if plan.len() > MAX_PLAN {
        return Err(Fail::new(Code::TooLarge));
    }
    let new: Vec<&String> = asked
        .people
        .iter()
        .filter(|p| !present.contains(p))
        .collect();
    if !new.is_empty() {
        let query = "SELECT count(*) AS n FROM json_each(?2) j
            WHERE EXISTS (SELECT 1 FROM follows WHERE account_id = ?1 AND other_id = j.value AND shown = 1)
              AND EXISTS (SELECT 1 FROM follows WHERE account_id = j.value AND other_id = ?1 AND shown = 1)";
        let friends = store::number(sql!(&call.db, query, caller.id, json(&new)?)?).await?;
        let about = About::Invitee {
            mutual: friends == new.len() as i64,
        };
        may(Some(&who(&caller)), Action::Invite, about)?;
    }
    let added: Vec<String> = new.iter().map(|p| p.to_string()).collect();
    let (asks, new) = (!new.is_empty(), json(&new)?);
    // Whether the day, time or workout of one there is already differs, and if so whether the time does.
    let mut differs = None;

    let every = i64::from(asked.every);
    // A friend still, when it is written: a block may have come meanwhile.
    let friend = "EXISTS (SELECT 1 FROM follows WHERE account_id = ?4 AND other_id = j.value AND shown = 1)
        AND EXISTS (SELECT 1 FROM follows WHERE account_id = j.value AND other_id = ?4 AND shown = 1)";
    let mut statements = Vec::new();
    match &old {
        None => {
            let query = "INSERT INTO meets (id, host_id, code, plan, starts, last_start, every)
                         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)";
            let code = team::new_code(CODE)?;
            let dates = json(&asked.starts)?;
            statements.push(sql!(
                &call.db, query, id, caller.id, code, plan, dates, last, every
            )?);
            let add = format!(
                "INSERT INTO meet_people (meet_id, account_id) SELECT ?1, j.value FROM json_each(?2) j
                 WHERE ?3 AND {friend} ON CONFLICT DO NOTHING"
            );
            statements.push(sql!(&call.db, &add, id, new, 1, caller.id)?);
        }
        Some(old) => {
            // One date alone moves; else the dates are as sent.
            let (starts, shifted) = match asked.moving {
                Some(from) => {
                    let (dates, to) = shift(old, &asked.starts, asked.every, from, call.now)?;
                    (dates, Some((from, to)))
                }
                None if asked.every && old.every != 0 => {
                    (kept(old, &asked.starts, call.now)?, None)
                }
                None => (asked.starts.clone(), None),
            };
            let moved = shifted.is_none() && moved(old, &starts, asked.every, call.now)?;
            // One date moved alone is told, but nobody is asked again.
            if moved || shifted.is_some() || plan != old.plan {
                differs = Some(moved);
            }
            let removed: Vec<&String> = asked
                .remove
                .iter()
                .filter(|p| present.contains(p))
                .collect();
            // Whoever is taken out may hold the code.
            let code = if removed.is_empty() {
                None
            } else {
                Some(team::new_code(CODE)?)
            };
            // Everything is done only to what was changed: the same in each statement, and the last
            // one changes it.
            let same =
                "EXISTS (SELECT 1 FROM meets WHERE id = ?1 AND version = ?2 AND plan_version = ?3
                        AND cancelled_at IS NULL)";
            let (version, plan_version) = (old.version, old.plan_version);
            if moved {
                let again = format!(
                    "UPDATE meet_people SET answer = 'new', answered = 0 WHERE meet_id = ?1 AND {same}"
                );
                statements.push(sql!(&call.db, &again, id, version, plan_version)?);
            }
            if !removed.is_empty() {
                let out = format!(
                    "DELETE FROM meet_people WHERE meet_id = ?1 AND {same}
                     AND account_id IN (SELECT value FROM json_each(?4))"
                );
                let removed = json(&removed)?;
                statements.push(sql!(&call.db, &out, id, version, plan_version, removed)?);
            }
            // A session that has started goes with a time that is moved.
            let one_off = match (old.every, asked.every, &old.dates()?[..], &starts[..]) {
                (0, false, [was], [is]) if was.0 != is.0 => Some((was.0, is.0)),
                _ => None,
            };
            if let Some((was, is)) = one_off.or(shifted) {
                let along = format!(
                    "UPDATE OR REPLACE meet_starts SET start = ?5 WHERE meet_id = ?1 AND start = ?4
                     AND {same}"
                );
                statements.push(sql!(&call.db, &along, id, version, plan_version, was, is)?);
            }
            // Who skipped that date skips it where it is now.
            if let Some((was, is)) = shifted {
                let skip = format!(
                    "UPDATE meet_people SET skipped =
                       (SELECT json_group_array(CASE value WHEN ?4 THEN CAST(?5 AS INTEGER) ELSE value END)
                        FROM json_each(meet_people.skipped))
                     WHERE meet_id = ?1 AND {same}"
                );
                statements.push(sql!(&call.db, &skip, id, version, plan_version, was, is)?);
            }
            if asks {
                let add = format!(
                    "INSERT INTO meet_people (meet_id, account_id) SELECT ?1, j.value FROM json_each(?5) j
                     WHERE {same} AND {friend} ON CONFLICT DO NOTHING"
                );
                statements.push(sql!(
                    &call.db,
                    &add,
                    id,
                    version,
                    plan_version,
                    caller.id,
                    new
                )?);
            }
            let last = starts.last().map_or(last, |d| d.0);
            // One skipped at the end stays skipped.
            let query = "UPDATE meets SET plan = ?4, starts = ?5,
                last_start = CASE WHEN ?6 THEN ?7 ELSE max(last_start, ?7) END, every = ?8,
                version = ?2 + ?6, plan_version = ?9, code = ifnull(?10, code)
                WHERE id = ?1 AND version = ?2 AND plan_version = ?3 AND cancelled_at IS NULL";
            statements.push(sql!(
                &call.db,
                query,
                id,
                version,
                plan_version,
                plan,
                json(&starts)?,
                i64::from(moved),
                last,
                every,
                plan_version + i64::from(plan != old.plan || shifted.is_some()),
                code
            )?);
            statements.push(unless_done(call, &write)?);
        }
    }
    let did = store::once(&call.db, &write, call.now, statements).await?;
    // Another change came first, and nothing of this one was done.
    if !store::seen(&call.db, &write).await? {
        return Err(Fail::new(Code::Changed));
    }
    if did && push::on(&call.env) {
        let (asked, others): (Vec<String>, Vec<String>) =
            push::or_none(guests(call, id, false, None).await)
                .into_iter()
                .partition(|p| added.contains(p));
        call.tell(Kind::Asked, &caller.id, asked);
        if let Some(moved) = differs {
            // Another time asks everyone again, also who had said no.
            let others = others
                .into_iter()
                .filter(|p| moved || !refused.contains(p))
                .collect();
            call.tell(Kind::Changed, &caller.id, others);
        }
    }
    let meet = live(call, "id", id).await?;
    reply::private(&detail(call, &caller, meet).await?)
}

/// A code as it may be typed.
fn typed(code: &str) -> String {
    let code: String = code
        .chars()
        .filter(|c| !matches!(c, ' ' | '-'))
        .take(CODE + 1)
        .collect();
    code.to_ascii_uppercase()
}

async fn count_try(call: &Call, account: &str) -> Answer<()> {
    call.count(account, "join_day", "joins_today", team::TRIES_A_DAY)
        .await
}

/// What one is asked into by a code.
pub async fn look(call: &mut Call) -> Answer {
    let caller = adult(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let asked: Look = web::parse(&call.body(1024).await?)?;
    team::has_name(call, &caller.id).await?;
    count_try(call, &caller.id).await?;
    let meet = live(call, "code", &typed(&asked.code)).await?;
    let standing = standing(call, &meet, &caller.id).await?;
    let_in(&caller, &meet, &standing, true, Action::See)?;
    reply::private(&Preview {
        host: meet.host(),
        starts: meet.dates()?,
        every: meet.every != 0,
        version: meet.version,
        plan: meet.file()?,
        id: meet.id,
    })
}

pub async fn answer(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let write = call.write(&caller, &body).await?;
    may(Some(&who(&caller)), Action::Plan, About::NewMeet)?;
    let reply: Reply = web::parse(&body)?;
    if !write.done {
        say(call, &caller, id, &write, &reply).await?;
    }
    // Who says no by the code without being in stays out, and is shown nothing of who is.
    if reply.answer == Said::No && reply.code.is_some() && reply.start.is_none() {
        let query = "SELECT count(*) AS n FROM meet_people WHERE meet_id = ?1 AND account_id = ?2";
        if store::number(sql!(&call.db, query, id, caller.id)?).await? == 0 {
            return reply::done();
        }
    }
    let (meet, _) = mine(call, &caller, id).await?;
    reply::private(&one(call, &caller.id, meet).await?)
}

async fn say(
    call: &mut Call,
    caller: &Caller,
    id: &str,
    write: &Write,
    reply: &Reply,
) -> Answer<()> {
    let said = match reply.answer {
        Said::Yes => "yes",
        Said::No => "no",
        Said::New | Said::Seen => return Err(Fail::new(Code::BadRequest)),
    };
    team::has_name(call, &caller.id).await?;
    let meet = live(call, "id", id).await?;
    let standing = standing(call, &meet, &caller.id).await?;
    // A code is a try at getting in only for who is not in.
    let by_code = match &reply.code {
        Some(code) if standing.asked == 0 => {
            count_try(call, &caller.id).await?;
            typed(code) == meet.code
        }
        _ => false,
    };
    let_in(caller, &meet, &standing, by_code, Action::Answer)?;
    if reply.version != meet.version {
        return Err(Fail::new(Code::Changed));
    }
    if standing.asked == 0 && reply.answer == Said::No && reply.start.is_none() {
        store::once(&call.db, write, call.now, Vec::new()).await?;
        return Ok(());
    }
    // What the host knows already is not told again.
    let news = push::on(&call.env) && push::or_none(news(call, id, caller, reply, said).await);
    let statement = match reply.start {
        None => {
            // Asked again in the statement: a change, a block or one person too many may have come.
            let query = "INSERT INTO meet_people (meet_id, account_id, answer, answered)
                SELECT m.id, ?2, ?3, m.version FROM meets m
                WHERE m.id = ?1 AND m.version = ?4 AND m.cancelled_at IS NULL
                  AND ((SELECT count(*) FROM meet_people WHERE meet_id = ?1) < ?5
                    OR EXISTS (SELECT 1 FROM meet_people WHERE meet_id = ?1 AND account_id = ?2))
                  AND NOT EXISTS (SELECT 1 FROM blocks WHERE account_id = ?2 AND other_id = m.host_id)
                  AND NOT EXISTS (SELECT 1 FROM blocks WHERE account_id = m.host_id AND other_id = ?2)
                ON CONFLICT (meet_id, account_id) DO UPDATE SET answer = excluded.answer, answered = excluded.answered";
            sql!(
                &call.db,
                query,
                id,
                caller.id,
                said,
                reply.version,
                PEOPLE as i64 - 1
            )?
        }
        Some(start) => {
            // One date is skipped or taken back by who is in already.
            if standing.asked == 0 || !meet.dates()?.iter().any(|d| d.0 == start) {
                return Err(Fail::new(Code::NotFound));
            }
            #[derive(Deserialize)]
            struct Skipped {
                skipped: String,
            }
            let query = "SELECT skipped FROM meet_people WHERE meet_id = ?1 AND account_id = ?2";
            let row = store::one::<Skipped>(sql!(&call.db, query, id, caller.id)?).await?;
            let row = row.ok_or_else(|| Fail::new(Code::NotFound))?;
            let mut skipped: Vec<i64> =
                serde_json::from_str(&row.skipped).map_err(Fail::internal)?;
            // Those passed go as they are met.
            skipped.retain(|t| *t != start && *t > call.now - OVER_MS);
            if said == "no" {
                skipped.push(start);
                skipped.sort_unstable();
            }
            let query =
                "UPDATE meet_people SET skipped = ?3 WHERE meet_id = ?1 AND account_id = ?2
                AND EXISTS (SELECT 1 FROM meets WHERE id = ?1 AND version = ?4 AND cancelled_at IS NULL)";
            let skipped = json(&skipped)?;
            sql!(&call.db, query, id, caller.id, skipped, reply.version)?
        }
    };
    let statements = vec![statement, unless_done(call, write)?];
    let did = store::once(&call.db, write, call.now, statements).await?;
    if store::seen(&call.db, write).await? {
        if did && news {
            call.tell(Kind::Answered, &caller.id, vec![meet.host_id.clone()]);
        }
        return Ok(());
    }
    // Overtaken: by a new time, or by what keeps them out.
    let now = live(call, "id", id).await?;
    Err(Fail::new(if now.version != reply.version {
        Code::Changed
    } else {
        Code::NotFound
    }))
}

/// Whether an answer says something else than the one there is.
async fn news(call: &Call, id: &str, caller: &Caller, reply: &Reply, said: &str) -> Answer<bool> {
    #[derive(Deserialize)]
    struct Before {
        answer: String,
        skipped: String,
    }
    let query = "SELECT answer, skipped FROM meet_people WHERE meet_id = ?1 AND account_id = ?2";
    let before = store::one::<Before>(sql!(&call.db, query, id, caller.id)?).await?;
    Ok(match (reply.start, before) {
        (None, before) => before.is_none_or(|b| b.answer != said),
        (Some(start), Some(before)) => {
            let skipped: Vec<i64> =
                serde_json::from_str(&before.skipped).map_err(Fail::internal)?;
            skipped.contains(&start) != (said == "no")
        }
        (Some(_), None) => false,
    })
}

/// Takes one date of it out, or all of it back.
pub async fn cancel(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write(&caller, b"").await?;
    if write.done {
        return reply::done();
    }
    let one = match call.query("start")? {
        Some(start) => Some(
            start
                .parse::<i64>()
                .map_err(|_| Fail::new(Code::BadRequest))?,
        ),
        None => None,
    };
    let meet = read(call, "id", id).await?;
    let meet = meet.ok_or_else(|| Fail::new(Code::NotFound))?;
    // To anyone but the host it is not there.
    let standing = standing(call, &meet, &caller.id).await?;
    let_in(&caller, &meet, &standing, false, Action::Run)?;
    if meet.cancelled_at.is_some() {
        return reply::done();
    }
    let dates = meet.dates()?;
    let all = match one {
        None => true,
        Some(start) if !dates.iter().any(|d| d.0 == start) => return reply::done(),
        Some(_) => meet.every == 0,
    };
    // Who was coming, asked before they are taken off it.
    let date = one.filter(|_| !all);
    let over = date.is_some_and(|start| start <= call.now - OVER_MS);
    let told = if push::on(&call.env) && !meet.gone(call.now) && !over {
        push::or_none(guests(call, id, true, date).await)
    } else {
        Vec::new()
    };
    let statements = if all {
        // What a report is about stays until a person has looked: the daily job.
        let cancel = "UPDATE meets SET cancelled_at = ?2, plan = CASE WHEN EXISTS
            (SELECT 1 FROM reports r WHERE r.account_id = meets.host_id AND r.closed = 0)
            THEN plan ELSE '' END WHERE id = ?1";
        vec![
            sql!(&call.db, cancel, id, call.now)?,
            sql!(&call.db, "DELETE FROM meet_people WHERE meet_id = ?1", id)?,
            sql!(&call.db, "DELETE FROM meet_starts WHERE meet_id = ?1", id)?,
        ]
    } else {
        // Taken out of what is there now, and the host's other phone hears of it.
        let query = "UPDATE meets SET plan_version = plan_version + 1, starts =
            (SELECT json_group_array(json(value)) FROM json_each(meets.starts)
             WHERE json_extract(value, '$[0]') <> ?2)
            WHERE id = ?1 AND cancelled_at IS NULL
              AND EXISTS (SELECT 1 FROM json_each(meets.starts) WHERE json_extract(value, '$[0]') = ?2)";
        vec![sql!(&call.db, query, id, one)?]
    };
    if store::once(&call.db, &write, call.now, statements).await? {
        call.tell(Kind::Cancelled, &caller.id, told);
    }
    reply::done()
}

/// Who is on it besides the host. With `coming`, without who said no, to it or to `date`.
async fn guests(call: &Call, id: &str, coming: bool, date: Option<i64>) -> Answer<Vec<String>> {
    #[derive(Deserialize)]
    struct Id {
        account_id: String,
    }
    let query =
        "SELECT account_id FROM meet_people WHERE meet_id = ?1 AND (NOT ?2 OR answer <> 'no')
        AND (?3 IS NULL OR NOT EXISTS (SELECT 1 FROM json_each(skipped) WHERE value = ?3))";
    let coming = i64::from(coming);
    let rows: Vec<Id> = store::all(sql!(&call.db, query, id, coming, date)?).await?;
    Ok(rows.into_iter().map(|r| r.account_id).collect())
}

/// Who said they come to the date at `start`.
async fn coming(call: &Call, id: &str, start: i64) -> Answer<Vec<String>> {
    #[derive(Deserialize)]
    struct Id {
        account_id: String,
    }
    let query = "SELECT account_id FROM meet_people WHERE meet_id = ?1 AND answer = 'yes'
        AND NOT EXISTS (SELECT 1 FROM json_each(skipped) WHERE value = ?2)";
    let rows: Vec<Id> = store::all(sql!(&call.db, query, id, start)?).await?;
    Ok(rows.into_iter().map(|r| r.account_id).collect())
}

/// The running team workout of a date.
async fn started(call: &Call, meet: &str, start: i64) -> Answer<Option<String>> {
    #[derive(Deserialize)]
    struct Team {
        team_id: String,
    }
    let query = "SELECT s.team_id FROM meet_starts s JOIN teams t ON t.id = s.team_id
                 WHERE s.meet_id = ?1 AND s.start = ?2 AND t.ends_at > ?3";
    let found = store::one::<Team>(sql!(&call.db, query, meet, start, call.now)?).await?;
    Ok(found.map(|t| t.team_id))
}

/// Gets into the date's team workout, which another has started.
async fn join(call: &Call, caller: &Caller, write: &Write, team: &str) -> Answer {
    match team::current_of(call, &caller.id).await? {
        Some(row) if row.id == team => return team::current_team(call, caller).await,
        Some(_) => return Err(team::already_in_one()),
        None => {}
    }
    // Full, removed by the host or a block with someone in it: as for a code.
    if !team::open_to(call, team, &caller.id, None).await? {
        return Err(Fail::new(Code::NotFound));
    }
    team::add(call, write, team, &caller.id).await?;
    team::joined(call, caller, team).await
}

pub async fn start(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let write = call.write(&caller, &body).await?;
    if write.done {
        return team::current_team(call, &caller).await;
    }
    may(Some(&who(&caller)), Action::Plan, About::NewMeet)?;
    team::has_name(call, &caller.id).await?;
    let Start { start } = web::parse(&body)?;
    let meet = live(call, "id", id).await?;
    let standing = standing(call, &meet, &caller.id).await?;
    let_in(&caller, &meet, &standing, false, Action::Start)?;
    let near = call.now >= start - EARLY_MS && call.now < start + OVER_MS;
    if !near || !meet.dates()?.iter().any(|d| d.0 == start) {
        return Err(Fail::new(Code::NotFound));
    }
    if let Some(team) = started(call, id, start).await? {
        return join(call, &caller, &write, &team).await;
    }
    let plan = team::one_workout(meet.plan.as_bytes())?;
    // Written with the session, all or nothing: of two at once, one is refused here and joins.
    let opened = team::open(call, &caller, &write, &meet.host_id, plan, |call, team| {
        let over = "DELETE FROM meet_starts WHERE meet_id = ?1 AND start = ?2
                    AND NOT EXISTS (SELECT 1 FROM teams WHERE id = team_id AND ends_at > ?3)";
        let note = "INSERT INTO meet_starts (meet_id, start, team_id) VALUES (?1, ?2, ?3)";
        Ok(vec![
            sql!(&call.db, over, id, start, call.now)?,
            sql!(&call.db, note, id, start, team)?,
        ])
    })
    .await;
    match opened {
        Ok(()) => {
            if push::on(&call.env) {
                let mut to = push::or_none(coming(call, id, start).await);
                to.push(meet.host_id.clone());
                call.tell(Kind::Started, &caller.id, to);
            }
            team::current_team(call, &caller).await
        }
        Err(fail) => match started(call, id, start).await? {
            Some(team) => join(call, &caller, &write, &team).await,
            None => Err(fail),
        },
    }
}

/// With a block, or when either stops following: each goes out of what the other planned. Run its
/// statements with what takes the other away.
pub async fn part(call: &Call, me: &str, other: &str) -> Answer<Vec<D1PreparedStatement>> {
    #[derive(Deserialize)]
    struct Id {
        id: String,
    }
    let query =
        "SELECT m.id FROM meets m JOIN meet_people p ON p.meet_id = m.id AND p.account_id = ?2
        WHERE m.host_id = ?1 AND m.cancelled_at IS NULL
        UNION ALL
        SELECT m.id FROM meets m JOIN meet_people p ON p.meet_id = m.id AND p.account_id = ?1
        WHERE m.host_id = ?2 AND m.cancelled_at IS NULL";
    let mut statements = Vec::new();
    // Whoever is taken out may hold the code.
    for meet in store::all::<Id>(sql!(&call.db, query, me, other)?).await? {
        let renew = "UPDATE meets SET code = ?2 WHERE id = ?1";
        statements.push(sql!(&call.db, renew, meet.id, team::new_code(CODE)?)?);
    }
    let out = "DELETE FROM meet_people WHERE
        (account_id = ?2 AND meet_id IN (SELECT id FROM meets WHERE host_id = ?1))
        OR (account_id = ?1 AND meet_id IN (SELECT id FROM meets WHERE host_id = ?2))";
    statements.push(sql!(&call.db, out, me, other)?);
    Ok(statements)
}
