//! Published plans: publishing, finding, counting who trains with them, and reporting.
use brawno_api::{About, Code, Person, PlanSummary, Report, Status, Use};
use fit_plan::Place;
use serde::Deserialize;

use crate::{
    catalog, check,
    may::{may, About as Thing, Action},
    people,
    reply::{self, Answer, Fail},
    session::{self, Caller},
    store::{self, sql},
    web::{self, Call},
};

/// The most plans one account publishes.
const MOST: i64 = 50;
/// The most plans of one author that wait for review at once.
const MOST_WAITING: i64 = 3;
/// Reports from this many accounts take a plan out until a person has looked.
const HIDE_AFTER: i64 = 3;
const MOST_REPORTS_A_DAY: i64 = 20;

#[derive(Deserialize)]
struct Row {
    id: String,
    title: String,
    about: String,
    place: Place,
    days: i64,
    uses: i64,
    version: i64,
    updated_at: i64,
    status: Status,
    owner_id: String,
    handle: Option<String>,
    author: String,
    n: i64,
}

impl Row {
    fn summary(self) -> PlanSummary {
        PlanSummary {
            author: Person {
                id: self.owner_id,
                handle: self.handle,
                name: self.author,
            },
            id: self.id,
            title: self.title,
            about: self.about,
            place: self.place,
            days: self.days,
            uses: self.uses,
            version: self.version,
            updated_at: self.updated_at,
            status: self.status,
        }
    }
}

async fn find(call: &Call, id: &str) -> Answer<Option<Row>> {
    if !check::id(id) {
        return Ok(None);
    }
    let query =
        "SELECT p.id, p.title, p.about, p.place, p.days, p.uses, p.version, p.updated_at, p.status,
                 p.owner_id, a.handle, a.name AS author, p.n
                 FROM plans p JOIN accounts a ON a.id = p.owner_id WHERE p.id = ?1";
    store::one(sql!(&call.db, query, id)?).await
}

/// The plan, if the caller may do this with it.
async fn allowed(call: &Call, caller: &Option<Caller>, action: Action, id: &str) -> Answer<Row> {
    let plan = find(call, id).await?;
    let plan = plan.ok_or_else(|| Fail::new(Code::NotFound))?;
    let about = Thing::Plan {
        owner: &plan.owner_id,
        status: plan.status,
        blocked: people::between(call, caller, &plan.owner_id).await?,
    };
    may(people::who(caller).as_ref(), action, about)?;
    Ok(plan)
}

/// What the author is told after publishing: the plan as it is now.
async fn current(call: &Call, id: &str) -> Answer {
    match find(call, id).await? {
        Some(plan) => reply::json(&plan.summary()),
        // Taken down since: sending the publishing again does not bring it back.
        None => reply::done(),
    }
}

pub async fn publish(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    if !check::id(id) {
        return Err(Fail::saying(
            Code::BadRequest,
            "A plan's id is 32 hexadecimal digits",
        ));
    }
    let body = call.body(fit_plan::MAX_BYTES).await?;
    let write = call.write(&caller, &body).await?;
    let trusted = caller.trusted;
    let owner = caller.id.clone();
    let caller = Some(caller);
    let existing = find(call, id).await?;
    if call.seen(&write).await? {
        return current(call, id).await;
    }

    match &existing {
        Some(plan) => {
            allowed(call, &caller, Action::Change, &plan.id).await?;
        }
        None => may(
            people::who(&caller).as_ref(),
            Action::Publish,
            Thing::NewPlan,
        )?,
    }
    let query = "SELECT name <> '' AS n FROM accounts WHERE id = ?1";
    if store::number(sql!(&call.db, query, owner)?).await? == 0 {
        return Err(Fail::new(Code::NameNeeded));
    }
    let text = std::str::from_utf8(&body).map_err(|_| Fail::new(Code::BadPlan))?;
    let plan = fit_plan::read_strictly(text, catalog::is_timed).map_err(|e| {
        // The message can repeat names from the file, so it is kept short.
        let said: String = format!("{e:#}").chars().take(300).collect();
        Fail::saying(Code::BadPlan, said)
    })?;
    let file = serde_json::to_string(&plan).map_err(Fail::internal)?;
    let place = match plan.place {
        Place::Gym => "gym",
        Place::Dumbbells => "dumbbells",
        Place::None => "none",
    };

    if existing.is_none() {
        let query = "SELECT count(*) AS n FROM plans WHERE owner_id = ?1";
        let waiting = "SELECT count(*) AS n FROM plans WHERE owner_id = ?1 AND status = 'waiting'";
        if store::number(sql!(&call.db, query, owner)?).await? >= MOST
            || (!trusted && store::number(sql!(&call.db, waiting, owner)?).await? >= MOST_WAITING)
        {
            return Err(Fail::new(Code::TooMany));
        }
    }
    let status = if trusted { "listed" } else { "waiting" };
    // A plan that was hidden or rejected stays so: changing it does not get it past the person who
    // has to look.
    let upsert = "INSERT INTO plans (n, id, owner_id, status, title, about, place, days, file, created_at, updated_at)
                  VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?10)
                  ON CONFLICT (id) DO UPDATE SET
                    status = CASE WHEN plans.status IN ('hidden', 'rejected') THEN plans.status ELSE excluded.status END,
                    title = excluded.title, about = excluded.about, place = excluded.place, days = excluded.days,
                    file = excluded.file, version = plans.version + 1, updated_at = excluded.updated_at
                  WHERE plans.owner_id = excluded.owner_id AND plans.file <> excluded.file";
    let upsert = sql!(
        &call.db,
        upsert,
        call.order_number()?,
        id,
        owner,
        status,
        plan.title,
        plan.about,
        place,
        plan.days,
        file,
        call.now
    )?;
    // A changed plan may be reported again by those who reported what it was before.
    let reopen = "DELETE FROM reports WHERE plan_id = ?1 AND closed = 1
                  AND EXISTS (SELECT 1 FROM plans WHERE id = ?1 AND file <> ?2)";
    let reopen = sql!(&call.db, reopen, id, file)?;
    store::once(&call.db, &write, call.now, vec![reopen, upsert]).await?;
    current(call, id).await
}

pub async fn take_down(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write(&caller, b"").await?;
    if call.seen(&write).await? {
        return reply::done();
    }
    let owner = caller.id.clone();
    if find(call, id).await?.is_some() {
        allowed(call, &Some(caller), Action::Change, id).await?;
    }
    let query = "DELETE FROM plans WHERE id = ?1 AND owner_id = ?2";
    let delete = sql!(&call.db, query, id, owner)?;
    store::once(&call.db, &write, call.now, vec![delete]).await?;
    reply::done()
}

/// A plan with its file, which only this needs: it can be 256 KB, and reading it costs processor time.
pub async fn get(call: &mut Call, id: &str) -> Answer {
    let caller = session::caller(call).await?;
    let plan = allowed(call, &caller, Action::See, id).await?;
    #[derive(Deserialize)]
    struct File {
        file: String,
    }
    let query = sql!(&call.db, "SELECT file FROM plans WHERE id = ?1", id)?;
    let file = store::one::<File>(query).await?;
    let file = file.ok_or_else(|| Fail::new(Code::NotFound))?.file;
    // A `brawno_api::PlanDetail`, put together without reading through the file again: we wrote it.
    let summary = serde_json::to_string(&plan.summary()).map_err(Fail::internal)?;
    reply::text(format!(r#"{{"summary":{summary},"plan":{file}}}"#))
}

fn summaries(rows: Vec<Row>, cursor: impl Fn(&Row) -> String) -> Answer {
    reply::json(&store::page(rows, cursor, Row::summary))
}

pub async fn browse(call: &mut Call) -> Answer {
    let caller = session::caller(call).await?;
    let viewer = caller.map(|c| c.id);
    let bad = || Fail::new(Code::BadRequest);
    let place = call.query("place")?;
    if place
        .as_deref()
        .is_some_and(|p| !["gym", "dumbbells", "none"].contains(&p))
    {
        return Err(bad());
    }
    let days = match call.query("days")? {
        None => None,
        Some(days) => Some(
            days.parse::<i64>()
                .ok()
                .filter(|d| (1..=7).contains(d))
                .ok_or_else(bad)?,
        ),
    };
    let cursor = call.query("cursor")?;
    let typed = call.query("q")?.unwrap_or_default();
    if typed.chars().count() > 100 {
        return Err(bad());
    }

    if !typed.trim().is_empty() {
        call.limit("LIMIT_SEARCH", &call.address()).await?;
        let [n] = check::cursor(cursor.as_deref())?;
        let rows = match check::search(&typed, place.as_deref(), days) {
            None => Vec::new(),
            Some(asked) => {
                let query = include_str!("queries/search.sql");
                store::all(sql!(&call.db, query, asked, n, viewer)?).await?
            }
        };
        return summaries(rows, |r| r.n.to_string());
    }
    let [uses, n] = check::cursor(cursor.as_deref())?;
    let db = &call.db;
    let statement = match (place, days) {
        (None, None) => sql!(db, include_str!("queries/browse.sql"), uses, n, viewer),
        (Some(place), None) => {
            sql!(
                db,
                include_str!("queries/browse_place.sql"),
                uses,
                n,
                viewer,
                place
            )
        }
        (None, Some(days)) => {
            sql!(
                db,
                include_str!("queries/browse_days.sql"),
                uses,
                n,
                viewer,
                days
            )
        }
        (Some(place), Some(days)) => {
            let query = include_str!("queries/browse_place_days.sql");
            sql!(db, query, uses, n, viewer, place, days)
        }
    }?;
    summaries(store::all(statement).await?, |r| {
        format!("{}.{}", r.uses, r.n)
    })
}

async fn by_owner(call: &Call, query: &str, owner: &str) -> Answer {
    let [n] = check::cursor(call.query("cursor")?.as_deref())?;
    let rows = store::all(sql!(&call.db, query, owner, n)?).await?;
    summaries(rows, |r| r.n.to_string())
}

pub async fn mine(call: &mut Call) -> Answer {
    let caller = people::own(call).await?;
    by_owner(call, include_str!("queries/my_plans.sql"), &caller.id).await
}

/// The listed plans of someone whose profile the caller may see.
pub async fn theirs(call: &mut Call, handle: &str) -> Answer {
    let caller = session::caller(call).await?;
    let profile = people::seen_by(call, &caller, handle).await?;
    by_owner(call, include_str!("queries/their_plans.sql"), &profile.id).await
}

/// Counts an account once, and only with its consent. Without it nothing is stored.
pub async fn count_use(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let write = call.write(&caller, &body).await?;
    let asked: Use = web::parse(&body)?;
    if !asked.consent || call.seen(&write).await? {
        return reply::done();
    }
    let me = caller.id.clone();
    let plan = allowed(call, &Some(caller), Action::Use, id).await?;
    // Authors do not count for their own plans.
    let query = "INSERT INTO plan_uses (plan_id, account_id) SELECT ?1, ?2 WHERE ?2 <> ?3
                 ON CONFLICT (plan_id, account_id) DO NOTHING";
    let insert = sql!(&call.db, query, id, me, plan.owner_id)?;
    store::once(&call.db, &write, call.now, vec![insert]).await?;
    reply::done()
}

pub async fn report(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(8 * 1024).await?;
    let write = call.write(&caller, &body).await?;
    if call.seen(&write).await? {
        return reply::done();
    }
    let mut report: Report = web::parse(&body)?;
    fit_plan::text(&mut report.note, "note", 500)
        .map_err(|e| Fail::saying(Code::BadRequest, e.to_string()))?;
    let me = caller.id.clone();
    let caller = Some(caller);
    let (plan, account) = match report.about {
        About::Plan => {
            allowed(call, &caller, Action::Report, &report.id).await?;
            (Some(report.id.as_str()), None)
        }
        About::Profile => {
            people::allowed(call, &caller, Action::Report, &report.id).await?;
            (None, Some(report.id.as_str()))
        }
    };
    let query = "SELECT count(*) AS n FROM reports WHERE reporter_id = ?1 AND created_at > ?2";
    let today = sql!(&call.db, query, me, call.now - 86_400_000)?;
    if store::number(today).await? >= MOST_REPORTS_A_DAY {
        return Err(Fail::new(Code::TooMany));
    }
    let reason = serde_json::to_value(report.reason).map_err(Fail::internal)?;
    let reason = reason.as_str().unwrap_or("other");
    // Once for each reporter and thing.
    let insert = "INSERT INTO reports (reporter_id, plan_id, account_id, reason, note, created_at)
                  VALUES (?1, ?2, ?3, ?4, ?5, ?6) ON CONFLICT DO NOTHING";
    let mut statements = vec![sql!(
        &call.db,
        insert,
        me,
        plan,
        account,
        reason,
        report.note,
        call.now
    )?];
    if let Some(plan) = plan {
        // The author's next plans wait for review again.
        let distrust = "UPDATE accounts SET trusted = 0 WHERE id =
                        (SELECT owner_id FROM plans WHERE id = ?1 AND status IN ('listed', 'waiting'))
                        AND (SELECT count(*) FROM reports WHERE plan_id = ?1 AND closed = 0) >= ?2";
        let hide = "UPDATE plans SET status = 'hidden', updated_at = ?3 WHERE id = ?1
                    AND status IN ('listed', 'waiting') AND (SELECT count(*) FROM reports WHERE plan_id = ?1 AND closed = 0) >= ?2";
        statements.push(sql!(&call.db, distrust, plan, HIDE_AFTER)?);
        statements.push(sql!(&call.db, hide, plan, HIDE_AFTER, call.now)?);
    }
    store::once(&call.db, &write, call.now, statements).await?;
    reply::done()
}
