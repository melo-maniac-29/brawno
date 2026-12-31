//! Team workouts: who is in which session. What happens inside one is the business of its Durable
//! Object ([`crate::room`]).
//!
//! Whoever is taken out of a session is taken out of the object first and out of the database after,
//! so that a failure in between can be retried.
use brawno_api::{
    team::{CurrentTeam, Invite, Join, Preview, Team, GROUP, MAX_PLAN},
    Code, Page, Person,
};
use serde::Deserialize;
use worker::{D1Database, D1PreparedStatement, Env, Method, Request, RequestInit, Response};

use crate::{
    catalog, check,
    may::{may, About, Action, Who},
    reply::{self, Answer, Fail},
    session::{self, Caller},
    store::{self, sql, Write},
    web::{self, Call},
};

const LASTS_S: i64 = 6 * 3600;
const STARTS_A_DAY: i64 = 10;
/// Tries at getting into one, to look or to join, by code or invitation: joining is rare, guessing
/// is not.
pub(crate) const TRIES_A_DAY: i64 = 40;
const INVITES: i64 = 20;
/// No 0, 1, I, L or O, which are read as each other.
pub(crate) const LETTERS: &[u8] = b"23456789ABCDEFGHJKMNPQRSTUVWXYZ";
const CODE: usize = 8;

pub(crate) fn who(caller: &Caller) -> Who<'_> {
    Who {
        id: &caller.id,
        adult: caller.adult,
    }
}

#[derive(Deserialize)]
pub(crate) struct Row {
    pub(crate) id: String,
    host_id: Option<String>,
    code: String,
    ends_at: i64,
}

impl Row {
    fn team(self, me: &str, origin: &str) -> Team {
        let host = self.host_id.as_deref() == Some(me);
        let code = host.then_some(self.code);
        Team {
            link: code.as_ref().map(|code| format!("{origin}/t/{code}")),
            code,
            host,
            id: self.id,
            ends_at: self.ends_at,
        }
    }
}

/// The address the service was asked at, for the invite link.
fn origin(call: &Call) -> Answer<String> {
    Ok(call.req.url()?.origin().ascii_serialization())
}

/// The page behind an invite link.
pub async fn shared(code: &str) -> Answer {
    if code.len() != CODE || !code.bytes().all(|b| LETTERS.contains(&b)) {
        return Err(Fail::new(Code::NotFound));
    }
    let response = Response::from_html(crate::page::team(code))?;
    let headers = response.headers();
    headers.set("Content-Security-Policy", crate::page::POLICY)?;
    headers.set("Referrer-Policy", "no-referrer")?;
    Ok(response)
}

/// The running session the account is in.
pub(crate) async fn current_of(call: &Call, account: &str) -> Answer<Option<Row>> {
    let query = "SELECT t.id, t.host_id, t.code, t.ends_at FROM team_members m JOIN teams t ON t.id = m.team_id
                 WHERE m.account_id = ?1 AND t.ends_at > ?2";
    store::one(sql!(&call.db, query, account, call.now)?).await
}

async fn find(call: &Call, column: &str, value: &str) -> Answer<Option<Row>> {
    let query = format!(
        "SELECT id, host_id, code, ends_at FROM teams WHERE {column} = ?1 AND ends_at > ?2"
    );
    store::one(sql!(&call.db, &query, value, call.now)?).await
}

/// Whether the caller is in the session and whether they host it, as `may` wants it.
async fn mine(call: &Call, team: &str, me: &str) -> Answer<(bool, bool)> {
    let found = current_of(call, me).await?.filter(|row| row.id == team);
    Ok(match found {
        Some(row) => (true, row.host_id.as_deref() == Some(me)),
        None => (false, false),
    })
}

fn run_by(caller: &Caller, (member, host): (bool, bool), action: Action) -> Answer<()> {
    let about = About::Team {
        member,
        host,
        open: false,
    };
    Ok(may(Some(&who(caller)), action, about)?)
}

pub(crate) async fn has_name(call: &Call, account: &str) -> Answer<()> {
    let query = "SELECT name <> '' AS n FROM accounts WHERE id = ?1";
    if store::number(sql!(&call.db, query, account)?).await? == 0 {
        return Err(Fail::new(Code::NameNeeded));
    }
    Ok(())
}

pub(crate) fn already_in_one() -> Fail {
    Fail::saying(
        Code::TooMany,
        "Leave the team workout you are in before this one",
    )
}

pub(crate) fn new_code(length: usize) -> Answer<String> {
    let mut code = String::new();
    while code.len() < length {
        // Bytes at the top are left out, so that every letter is as likely.
        for byte in web::random::<16>()? {
            let even = 256 - 256 % LETTERS.len();
            if (byte as usize) < even && code.len() < length {
                code.push(LETTERS[byte as usize % LETTERS.len()] as char);
            }
        }
    }
    Ok(code)
}

/// Asks the session's object to do something.
async fn tell(call: &Call, team: &str, path: &str, body: Option<String>) -> Answer<()> {
    let mut init = RequestInit::new();
    init.with_method(Method::Post)
        .with_body(body.map(Into::into));
    let request = Request::new_with_init(&format!("http://team/{path}"), &init)?;
    let response = object(call, team)?.fetch_with_request(request).await?;
    if response.status_code() >= 300 {
        return Err(Fail::internal("the team object failed"));
    }
    Ok(())
}

fn object(call: &Call, team: &str) -> Answer<worker::Stub> {
    Ok(call
        .env
        .durable_object("TEAM")?
        .id_from_name(team)?
        .get_stub()?)
}

pub async fn start(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(MAX_PLAN).await?;
    let write = call.write(&caller, &body).await?;
    if write.done {
        return current_team(call, &caller).await;
    }
    may(Some(&who(&caller)), Action::Start, About::NewTeam)?;
    has_name(call, &caller.id).await?;
    let plan = one_workout(&body)?;
    open(call, &caller, &write, &caller.id, plan, |_, _| {
        Ok(Vec::new())
    })
    .await?;
    current_team(call, &caller).await
}

/// A plan file that a team can train: checked as a published one is, with one workout, and without
/// who wrote it.
pub(crate) fn one_workout(text: &[u8]) -> Answer<fit_plan::Plan> {
    let text = std::str::from_utf8(text).map_err(|_| Fail::new(Code::BadPlan))?;
    let mut plan = fit_plan::read_strictly(text, catalog::is_timed).map_err(|e| {
        let said: String = format!("{e:#}").chars().take(300).collect();
        Fail::saying(Code::BadPlan, said)
    })?;
    if plan.routines.len() != 1 {
        return Err(Fail::saying(Code::BadPlan, "A team trains one workout"));
    }
    plan.author = Default::default();
    Ok(plan)
}

/// Starts a session with the caller in it, hosted by `host`. `also` gives what is written with it,
/// all or nothing.
pub(crate) async fn open(
    call: &mut Call,
    caller: &Caller,
    write: &Write,
    host: &str,
    plan: fit_plan::Plan,
    also: impl FnOnce(&Call, &str) -> Answer<Vec<D1PreparedStatement>>,
) -> Answer<()> {
    if current_of(call, &caller.id).await?.is_some() {
        return Err(already_in_one());
    }
    call.count(&caller.id, "team_day", "teams_today", STARTS_A_DAY)
        .await?;

    // Set only by the tests, which cannot wait for hours.
    let lasts = call.env.var("TEAM_SECONDS").ok();
    let lasts = lasts.and_then(|v| v.to_string().parse().ok());
    let id = web::hex(&web::random::<16>()?);
    let code = new_code(CODE)?;
    let ends_at = call.now + lasts.unwrap_or(LASTS_S) * 1000;
    // The object first: should the database fail, the object's alarm removes it.
    let start = crate::room::Start {
        id: id.clone(),
        host: Some(host.to_string()),
        ends_at,
        plan,
    };
    let start = serde_json::to_string(&start).map_err(Fail::internal)?;
    tell(call, &id, "start", Some(start)).await?;

    // A session left from before that ran out but was not removed yet.
    let stale = "DELETE FROM team_members WHERE account_id = ?1
                 AND team_id IN (SELECT id FROM teams WHERE ends_at <= ?2)";
    let team = "INSERT INTO teams (id, host_id, code, ends_at) VALUES (?1, ?2, ?3, ?4)";
    let member = "INSERT INTO team_members (account_id, team_id) VALUES (?1, ?2)";
    let mut statements = vec![
        sql!(&call.db, stale, caller.id, call.now)?,
        sql!(&call.db, team, id, host, code, ends_at)?,
        sql!(&call.db, member, caller.id, id)?,
    ];
    statements.extend(also(call, &id)?);
    if let Err(fail) = store::once(&call.db, write, call.now, statements).await {
        // Nothing of it was written: its object goes now, not only when its time is up.
        if let Err(told) = tell(call, &id, "end", None).await {
            told.log("ending an unused team");
        }
        return Err(fail);
    }
    Ok(())
}

pub(crate) async fn current_team(call: &Call, caller: &Caller) -> Answer {
    let row = current_of(call, &caller.id).await?;
    let row = row.ok_or_else(|| Fail::new(Code::NotFound))?;
    reply::json(&row.team(&caller.id, &origin(call)?))
}

pub async fn current(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let row = current_of(call, &caller.id).await?;
    let origin = origin(call)?;
    reply::json(&CurrentTeam {
        team: row.map(|row| row.team(&caller.id, &origin)),
    })
}

/// Whether the session takes this account: not full, not removed by the host, and nobody in it has
/// blocked them or been blocked by them. With `only`, a block by anyone else in it is passed over.
pub(crate) async fn open_to(
    call: &Call,
    team: &str,
    account: &str,
    only: Option<String>,
) -> Answer<bool> {
    let query = "SELECT (SELECT count(*) FROM team_members WHERE team_id = ?1) < ?3
        AND NOT EXISTS (SELECT 1 FROM team_removed r JOIN sign_ins s ON s.key = r.key
          WHERE r.team_id = ?1 AND s.account_id = ?2)
        AND NOT EXISTS (SELECT 1 FROM team_members m JOIN blocks b ON b.account_id = ?2 AND b.other_id = m.account_id
          WHERE m.team_id = ?1)
        AND NOT EXISTS (SELECT 1 FROM team_members m JOIN blocks b ON b.account_id = m.account_id AND b.other_id = ?2
          WHERE m.team_id = ?1 AND (?4 IS NULL OR m.account_id = ?4)) AS n";
    let group = GROUP as i64;
    Ok(store::number(sql!(&call.db, query, team, account, group, only)?).await? != 0)
}

pub(crate) async fn mutual(call: &Call, a: &str, b: &str) -> Answer<bool> {
    let query = "SELECT count(*) AS n FROM follows WHERE shown = 1 AND
                 ((account_id = ?1 AND other_id = ?2) OR (account_id = ?2 AND other_id = ?1))";
    Ok(store::number(sql!(&call.db, query, a, b)?).await? == 2)
}

/// The session of a code or an invitation, if it takes the caller. Every refusal answers alike, so
/// that nobody learns of a block. The second value: the caller is in it already.
async fn admit(
    call: &mut Call,
    caller: &Caller,
    asked: Join,
    current: Option<&Row>,
    joining: bool,
) -> Answer<(Row, bool)> {
    may(Some(&who(caller)), Action::Join, About::NewTeam)?;
    has_name(call, &caller.id).await?;
    if asked.code.is_some() == asked.team.is_some() {
        return Err(Fail::new(Code::BadRequest));
    }
    call.count(&caller.id, "join_day", "joins_today", TRIES_A_DAY)
        .await?;
    let gone = || Fail::new(Code::NotFound);
    let team = match (asked.code, asked.team) {
        (Some(code), None) => {
            let code: String = code
                .chars()
                .filter(|c| !matches!(c, ' ' | '-'))
                .take(CODE + 1)
                .collect();
            find(call, "code", &code.to_ascii_uppercase())
                .await?
                .ok_or_else(gone)?
        }
        (None, Some(id)) => {
            let team = find(call, "id", &id).await?.ok_or_else(gone)?;
            let query =
                "SELECT count(*) AS n FROM team_invites WHERE account_id = ?1 AND team_id = ?2";
            let invited = store::number(sql!(&call.db, query, caller.id, team.id)?).await? != 0;
            let host = team.host_id.as_deref().ok_or_else(gone)?;
            if !invited || !mutual(call, host, &caller.id).await? {
                return Err(gone());
            }
            team
        }
        _ => return Err(Fail::new(Code::BadRequest)),
    };
    let member = current.is_some_and(|row| row.id == team.id);
    if !member {
        // Asked before anything about the session, so that nobody in one learns of a block by trying.
        if joining && current.is_some() {
            return Err(already_in_one());
        }
        // Looking is told of no block but the host's: it would name who is in there. Joining is
        // refused by anyone's.
        let only = (!joining).then(|| team.host_id.clone().unwrap_or_default());
        let about = About::Team {
            member,
            host: false,
            open: open_to(call, &team.id, &caller.id, only).await?,
        };
        may(Some(&who(caller)), Action::Join, about)?;
    }
    Ok((team, member))
}

/// What one is asked into, before accepting it.
pub async fn look(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let asked: Join = web::parse(&call.body(1024).await?)?;
    let current = current_of(call, &caller.id).await?;
    let (team, _) = admit(call, &caller, asked, current.as_ref(), false).await?;
    #[derive(Deserialize)]
    struct Host {
        name: String,
    }
    let query = "SELECT name FROM accounts WHERE id = ?1";
    let host = store::one::<Host>(sql!(&call.db, query, team.host_id)?).await?;
    let request = Request::new("http://team/plan", Method::Get)?;
    let mut response = object(call, &team.id)?.fetch_with_request(request).await?;
    if response.status_code() != 200 {
        return Err(Fail::new(Code::NotFound));
    }
    reply::json(&Preview {
        id: team.id,
        host: host.map(|h| h.name).unwrap_or_default(),
        plan: Box::new(response.json().await?),
    })
}

pub async fn join(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let write = call.write(&caller, &body).await?;
    let asked: Join = web::parse(&body)?;
    if write.done {
        return current_team(call, &caller).await;
    }
    let current = current_of(call, &caller.id).await?;
    let (team, member) = admit(call, &caller, asked, current.as_ref(), true).await?;
    if !member {
        add(call, &write, &team.id, &caller.id).await?;
    }
    joined(call, &caller, &team.id).await
}

/// The answer to whoever has just been let into `team`, and word of it to the others.
pub(crate) async fn joined(call: &Call, caller: &Caller, team: &str) -> Answer {
    let joined = current_of(call, &caller.id).await?;
    let joined = joined
        .filter(|row| row.id == team)
        .ok_or_else(|| Fail::new(Code::NotFound))?;
    // So that the others see them before their phone connects. If this is lost, it does.
    let path = format!("joined?account={}", caller.id);
    if let Err(fail) = tell(call, &joined.id, &path, None).await {
        fail.log("telling a team");
    }
    reply::json(&joined.team(&caller.id, &origin(call)?))
}

/// Lets the account in. The conditions are asked again in the statement, as a block, a removal or one
/// person too many may have arrived meanwhile.
pub(crate) async fn add(call: &Call, write: &Write, team: &str, account: &str) -> Answer<()> {
    let stale = "DELETE FROM team_members WHERE account_id = ?1
                 AND team_id IN (SELECT id FROM teams WHERE ends_at <= ?2)";
    let member = "INSERT INTO team_members (account_id, team_id)
        SELECT ?1, t.id FROM teams t WHERE t.id = ?2
        AND (SELECT count(*) FROM team_members WHERE team_id = t.id) < ?3
        AND NOT EXISTS (SELECT 1 FROM team_removed r JOIN sign_ins s ON s.key = r.key
          WHERE r.team_id = t.id AND s.account_id = ?1)
        AND NOT EXISTS (SELECT 1 FROM team_members m JOIN blocks b ON b.account_id = ?1 AND b.other_id = m.account_id
          WHERE m.team_id = t.id)
        AND NOT EXISTS (SELECT 1 FROM team_members m JOIN blocks b ON b.account_id = m.account_id AND b.other_id = ?1
          WHERE m.team_id = t.id)
        ON CONFLICT (account_id) DO NOTHING";
    let used = "DELETE FROM team_invites WHERE account_id = ?1 AND team_id = ?2";
    let group = GROUP as i64;
    let statements = vec![
        sql!(&call.db, stale, account, call.now)?,
        sql!(&call.db, member, account, team, group)?,
        sql!(&call.db, used, account, team)?,
    ];
    store::once(&call.db, write, call.now, statements).await?;
    Ok(())
}

pub async fn invite(call: &mut Call, team: &str, account: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write(&caller, b"").await?;
    if write.done {
        return reply::done();
    }
    run_by(&caller, mine(call, team, &caller.id).await?, Action::Run)?;
    let about = About::Invitee {
        mutual: mutual(call, &caller.id, account).await?,
    };
    may(Some(&who(&caller)), Action::Invite, about)?;
    let query = "INSERT INTO team_invites (account_id, team_id) SELECT ?1, ?2
                 WHERE (SELECT count(*) FROM team_invites WHERE team_id = ?2) < ?3
                 ON CONFLICT DO NOTHING";
    let insert = sql!(&call.db, query, account, team, INVITES)?;
    store::once(&call.db, &write, call.now, vec![insert]).await?;
    reply::done()
}

#[derive(Deserialize)]
struct Invited {
    team: String,
    ends_at: i64,
    id: String,
    handle: Option<String>,
    name: String,
    avatar: String,
}

pub async fn invites(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let query = include_str!("queries/my_invites.sql");
    // Under 18 there are none: nobody follows them.
    let rows: Vec<Invited> = store::all(sql!(&call.db, query, caller.id, call.now)?).await?;
    let items = rows.into_iter().map(|r| Invite {
        team: r.team,
        ends_at: r.ends_at,
        from: Person {
            id: r.id,
            handle: r.handle,
            name: r.name,
            avatar: r.avatar,
            may_name: false,
            week: None,
        },
    });
    reply::json(&Page {
        items: items.collect(),
        next: None,
    })
}

pub async fn decline(call: &mut Call, team: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write(&caller, b"").await?;
    if !write.done {
        let query = "SELECT count(*) AS n FROM team_invites WHERE account_id = ?1 AND team_id = ?2";
        if store::number(sql!(&call.db, query, caller.id, team)?).await? != 0 {
            let query = "DELETE FROM team_invites WHERE account_id = ?1 AND team_id = ?2";
            let delete = sql!(&call.db, query, caller.id, team)?;
            store::once(&call.db, &write, call.now, vec![delete]).await?;
        }
    }
    reply::done()
}

/// Ends the session for everyone.
pub async fn end(call: &mut Call, team: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write(&caller, b"").await?;
    if write.done {
        return reply::done();
    }
    run_by(&caller, mine(call, team, &caller.id).await?, Action::Run)?;
    tell(call, team, "end", None).await?;
    let delete = sql!(&call.db, "DELETE FROM teams WHERE id = ?1", team)?;
    store::once(&call.db, &write, call.now, vec![delete]).await?;
    reply::done()
}

/// Leaving, or the host removing someone.
pub async fn take_out(call: &mut Call, team: &str, account: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write(&caller, b"").await?;
    let mut removed = true;
    if account == caller.id {
        if !check::id(team) {
            return Err(Fail::new(Code::NotFound));
        }
        // Said again after coming back, it takes nobody out. Otherwise the object is told, even of
        // what was done already: it may not have heard.
        removed = mine(call, team, account).await?.0;
        if write.done && removed {
            return reply::done();
        }
        leave(call, team, account, false).await?;
    } else {
        if write.done {
            return reply::done();
        }
        run_by(&caller, mine(call, team, &caller.id).await?, Action::Run)?;
        if !mine(call, team, account).await?.0 {
            return Err(Fail::new(Code::NotFound));
        }
        remove(call, team, account).await?;
    }
    if !write.done && removed {
        store::once(&call.db, &write, call.now, Vec::new()).await?;
    }
    reply::done()
}

async fn remove(call: &Call, team: &str, account: &str) -> Answer<()> {
    tell(call, team, &format!("remove?account={account}"), None).await?;
    let bar =
        "INSERT INTO team_removed (team_id, key) SELECT ?1, key FROM sign_ins WHERE account_id = ?2
               ON CONFLICT DO NOTHING";
    let delete = "DELETE FROM team_members WHERE account_id = ?1 AND team_id = ?2";
    let uninvite = "DELETE FROM team_invites WHERE account_id = ?1 AND team_id = ?2";
    let batch = vec![
        sql!(&call.db, bar, team, account)?,
        sql!(&call.db, delete, account, team)?,
        sql!(&call.db, uninvite, account, team)?,
    ];
    call.db.batch(batch).await?;
    Ok(())
}

/// Takes the account out of the session, in the database first, so that no new socket of theirs is
/// let in, and then in its object. The last one to go ends it. `deleted` also forgets that they
/// hosted it.
async fn leave(call: &Call, team: &str, account: &str, deleted: bool) -> Answer<()> {
    let there = "SELECT count(*) AS n FROM teams WHERE id = ?1";
    if store::number(sql!(&call.db, there, team)?).await? == 0 {
        return Ok(());
    }
    let member = "DELETE FROM team_members WHERE account_id = ?1 AND team_id = ?2";
    let empty = "DELETE FROM teams WHERE id = ?1
                 AND NOT EXISTS (SELECT 1 FROM team_members WHERE team_id = ?1)";
    // In one go, so that the last two leaving together leave nothing behind.
    let batch = vec![
        sql!(&call.db, member, account, team)?,
        sql!(&call.db, empty, team)?,
    ];
    call.db.batch(batch).await?;
    if store::number(sql!(&call.db, there, team)?).await? == 0 {
        tell(call, team, "end", None).await
    } else {
        let path = format!("leave?account={account}&deleted={deleted}");
        tell(call, team, &path, None).await
    }
}

/// Before the account is deleted or signed out everywhere. Neither may fail because a session's object
/// does (its free day used up, say): what is left there goes when the session's time is up.
pub async fn quit(call: &Call, account: &str, deleted: bool) -> Answer<()> {
    #[derive(Deserialize)]
    struct In {
        team_id: String,
    }
    let query = "SELECT team_id FROM team_members WHERE account_id = ?1";
    if let Some(row) = store::one::<In>(sql!(&call.db, query, account)?).await? {
        if let Err(fail) = leave(call, &row.team_id, account, deleted).await {
            fail.log("leaving a team");
        }
    }
    Ok(())
}

/// After `me` blocked `other`: the two must not stay in one session. The host's block removes the
/// other; anyone else who blocks leaves, so that nothing is done to the other that would tell why.
pub async fn part(call: &Call, me: &str, other: &str) -> Answer<()> {
    if let Some(row) = current_of(call, me).await? {
        if mine(call, &row.id, other).await?.0 {
            if row.host_id.as_deref() == Some(me) {
                remove(call, &row.id, other).await?;
            } else {
                leave(call, &row.id, me, false).await?;
            }
        }
    }
    // Either may run a session they are not in themselves, as that of a planned workout the other
    // started.
    if let Some(row) = current_of(call, other).await? {
        if row.host_id.as_deref() == Some(me) {
            remove(call, &row.id, other).await?;
        }
    }
    if let Some(row) = current_of(call, me).await? {
        if row.host_id.as_deref() == Some(other) {
            leave(call, &row.id, me, false).await?;
        }
    }
    Ok(())
}

/// The web socket of a member, handed to the session's object.
pub async fn socket(call: &mut Call, team: &str) -> Answer<Response> {
    let caller = session::required(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let (member, host) = mine(call, team, &caller.id).await?;
    let about = About::Team {
        member,
        host,
        open: false,
    };
    may(Some(&who(&caller)), Action::See, about)?;
    let upgrade = call.header("Upgrade")?;
    if !upgrade.is_some_and(|u| u.eq_ignore_ascii_case("websocket")) || !check::id(team) {
        return Err(Fail::saying(Code::BadRequest, "This is a web socket"));
    }
    let request = Request::new("http://team/socket", Method::Get)?;
    request.headers().set("Upgrade", "websocket")?;
    request.headers().set("X-Account", &caller.id)?;
    let response = object(call, team)?.fetch_with_request(request).await?;
    match response.status_code() {
        101 => Ok(response),
        404 => Err(Fail::new(Code::NotFound)),
        // Someone was taken out while it was being opened: the phone tries again.
        409 => Err(Fail::new(Code::RateLimited)),
        _ => Err(Fail::internal("the team object refused a socket")),
    }
}

/// The daily job's part: whatever an alarm left of sessions that are over. A few at a time, as one run
/// may only ask for so much.
pub async fn sweep(env: &Env, db: &D1Database, now: i64) -> Answer<()> {
    #[derive(Deserialize)]
    struct Over {
        id: String,
    }
    let query = include_str!("queries/expired_teams.sql");
    for over in store::all::<Over>(sql!(db, query, now)?).await? {
        // Each on its own, so that one failing leaves the others.
        if let Err(fail) = remove_over(env, db, &over.id).await {
            fail.log("daily job: a team");
        }
    }
    Ok(())
}

/// Kept for tomorrow if the object cannot be told: its row is how it is found.
async fn remove_over(env: &Env, db: &D1Database, id: &str) -> Answer<()> {
    let request = Request::new("http://team/end", Method::Post)?;
    let object = env.durable_object("TEAM")?.id_from_name(id)?.get_stub()?;
    if object.fetch_with_request(request).await?.status_code() < 300 {
        let delete = "DELETE FROM teams WHERE id = ?1";
        sql!(db, delete, id)?.run().await?;
    }
    Ok(())
}
