//! Personal trainers: who coaches whom. That and the trainer's list are in the database; what a
//! client shares is in an object of their own ([`crate::coach_store`]).
//!
//! The database is written first and the object after. Every call to an object carries the
//! relation's number and sharing revision, so the object refuses what is older and drops what is no
//! longer shared before anything is read.
use brawno_api::{
    coach::{
        Accept, Client, Clients, End, Invitation, Invite, Invited, Kept, MyCoaching, Redeem, Share,
        Sharing, Summary, Trainer, MAX_CHANGES, MAX_SYNC, MAX_WORKOUTS,
    },
    Code, Person,
};
use serde::{Deserialize, Serialize};
use worker::{
    js_sys::Uint8Array, D1Database, D1PreparedStatement, Env, Method, Request, RequestInit,
    Response,
};

use crate::{
    check,
    may::{may, About, Action},
    notes, people,
    reply::{self, Answer, Fail},
    session::{self, Caller},
    store::{self, sql},
    web::{self, Call},
};

/// Clients one trainer may have, the same for every plan while all is free. A trigger holds it too.
const MOST_CLIENTS: i64 = 200;
/// Items one person may send in a day to a store, whatever they are: ten years of workouts over two
/// days, and 4% of the rows the objects may write in a day on the free plan.
const ITEMS_A_DAY: i64 = 2000;
/// The largest number a database here holds without losing part of it.
pub const MOST_EXACT: i64 = (1 << 53) - 1;
const INVITE_MS: i64 = 7 * 86_400_000;
/// No 0, 1, I, L or O, which are read as each other.
const LETTERS: &[u8] = b"23456789ABCDEFGHJKMNPQRSTUVWXYZ";
const CODE: usize = 10;

/// What the object is told about the relation with every call.
#[derive(Debug, Serialize, Deserialize)]
pub struct Head {
    pub n: i64,
    pub rev: i64,
    pub from_ms: i64,
    pub history: bool,
    pub weight: bool,
    pub notes: bool,
    /// The trainer is asking, or writing.
    pub trainer: bool,
}

/// The summary the object works out after a write.
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Listed {
    pub last_ms: Option<i64>,
    pub week_of: Option<String>,
    pub planned: i64,
    pub done: i64,
}

#[derive(Deserialize)]
struct Relation {
    client_id: String,
    trainer_id: String,
    n: i64,
    rev: i64,
    from_ms: i64,
    history: i64,
    weight: i64,
    notes: i64,
}

impl Relation {
    fn head(&self, trainer: bool) -> Head {
        Head {
            n: self.n,
            rev: self.rev,
            from_ms: self.from_ms,
            history: self.history != 0,
            weight: self.weight != 0,
            notes: self.notes != 0,
            trainer,
        }
    }

    fn sharing(&self) -> Sharing {
        Sharing {
            history: self.history != 0,
            weight: self.weight != 0,
            notes: self.notes != 0,
        }
    }
}

async fn relation(call: &Call, client: &str) -> Answer<Option<Relation>> {
    let query = "SELECT client_id, trainer_id, n, rev, from_ms, history, weight, notes
                 FROM coaching WHERE client_id = ?1";
    store::one(sql!(&call.db, query, client)?).await
}

/// The relation of this client, if the caller may do this with it.
async fn allowed(call: &Call, caller: &Caller, client: &str, action: Action) -> Answer<Relation> {
    let found = relation(call, client).await?;
    let found = found.ok_or_else(|| Fail::new(Code::NotFound))?;
    let about = About::Coaching {
        trainer: &found.trainer_id,
        client: &found.client_id,
    };
    may(Some(&who(caller)), action, about)?;
    Ok(found)
}

fn who(caller: &Caller) -> crate::may::Who<'_> {
    crate::may::Who {
        id: &caller.id,
        adult: caller.adult,
    }
}

#[derive(Deserialize)]
struct Own {
    name: String,
    clients: i64,
}

async fn own_row(call: &Call, id: &str) -> Answer<Own> {
    let query = "SELECT name, clients FROM accounts WHERE id = ?1";
    let found: Option<Own> = store::one(sql!(&call.db, query, id)?).await?;
    found.ok_or_else(|| Fail::new(Code::SignedOut))
}

async fn has_name(call: &Call, id: &str) -> Answer<()> {
    if own_row(call, id).await?.name.is_empty() {
        return Err(Fail::new(Code::NameNeeded));
    }
    Ok(())
}

#[derive(Deserialize)]
struct Open {
    code: String,
    expires_at: i64,
    client_id: Option<String>,
}

impl Open {
    fn invited(self) -> Invited {
        Invited {
            code: self.code,
            expires_at: self.expires_at,
            to: self.client_id,
        }
    }
}

pub async fn invite(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let write = call.write(&caller, &body).await?;
    // Worked out from the write, so that asking again gives the same one.
    let hash = web::keyed_hash(&call.env, "coach", &format!("{}/{}", caller.id, write.id)).await?;
    let code: String = (0..CODE)
        .map(|i| {
            let byte = u8::from_str_radix(&hash[i * 2..i * 2 + 2], 16).unwrap_or_default();
            char::from(LETTERS[usize::from(byte) % LETTERS.len()])
        })
        .collect();
    if !write.done {
        let asked: Invite = web::parse(&body)?;
        let mine = own_row(call, &caller.id).await?;
        let about = About::Trainer {
            clients: mine.clients,
            most: MOST_CLIENTS,
        };
        may(Some(&who(&caller)), Action::AskClient, about)?;
        has_name(call, &caller.id).await?;
        if let Some(to) = &asked.to {
            // Both follow each other, neither as a child. Whether they have a trainer already is
            // theirs to know.
            let query = "SELECT count(*) AS n FROM follows WHERE shown = 1
                         AND ((account_id = ?1 AND other_id = ?2) OR (account_id = ?2 AND other_id = ?1))";
            if !check::id(to) || store::number(sql!(&call.db, query, caller.id, to)?).await? != 2 {
                return Err(Fail::new(Code::NotFound));
            }
        }
        let query = "INSERT INTO coach_invites (code, trainer_id, client_id, expires_at)
                     VALUES (?1, ?2, ?3, ?4) ON CONFLICT (trainer_id, client_id)
                     DO UPDATE SET code = excluded.code, expires_at = excluded.expires_at";
        let insert = sql!(
            &call.db,
            query,
            code,
            caller.id,
            asked.to,
            call.now + INVITE_MS
        )?;
        store::once(&call.db, &write, call.now, vec![insert]).await?;
    }
    let query =
        "SELECT code, expires_at, client_id FROM coach_invites WHERE code = ?1 AND trainer_id = ?2";
    let made: Option<Open> = store::one(sql!(&call.db, query, code, caller.id)?).await?;
    reply::json(&made.ok_or_else(|| Fail::new(Code::NotFound))?.invited())
}

pub async fn invites(call: &mut Call) -> Answer {
    let caller = people::own(call).await?;
    let query = include_str!("queries/coach_invites.sql");
    let open: Vec<Open> = store::all(sql!(&call.db, query, caller.id, call.now)?).await?;
    reply::json(&open.into_iter().map(Open::invited).collect::<Vec<_>>())
}

/// The trainer takes an invitation back, or the one invited declines it.
pub async fn withdraw(call: &mut Call, code: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write(&caller, b"").await?;
    // A `DELETE` is not counted, so one that takes nothing away writes nothing.
    let code = code.to_ascii_uppercase();
    let query = "SELECT count(*) AS n FROM coach_invites
                 WHERE code = ?1 AND (trainer_id = ?2 OR client_id = ?2)";
    if !write.done && store::number(sql!(&call.db, query, code, caller.id)?).await? != 0 {
        let query =
            "DELETE FROM coach_invites WHERE code = ?1 AND (trainer_id = ?2 OR client_id = ?2)";
        let delete = sql!(&call.db, query, code, caller.id)?;
        store::once(&call.db, &write, call.now, vec![delete]).await?;
    }
    reply::done()
}

#[derive(Deserialize)]
struct Offer {
    trainer_id: String,
    expires_at: i64,
    handle: Option<String>,
    name: String,
    adult_month: i64,
}

/// The invitation with this code, if the caller may accept it. Every other code answers the same.
async fn offer(call: &Call, caller: &Caller, code: &str) -> Answer<Offer> {
    let query = "SELECT i.trainer_id, i.expires_at, a.handle, a.name, a.adult_month
                 FROM coach_invites i JOIN accounts a ON a.id = i.trainer_id
                 WHERE i.code = ?1 AND i.expires_at > ?2 AND (i.client_id IS NULL OR i.client_id = ?3)";
    let found: Option<Offer> =
        store::one(sql!(&call.db, query, code, call.now, caller.id)?).await?;
    let found = found.ok_or_else(|| Fail::new(Code::NotFound))?;
    let about = About::Offer {
        trainer: &found.trainer_id,
        trainer_adult: found.adult_month <= call.month(),
        blocked: people::between(call, &Some(caller.clone()), &found.trainer_id).await?,
    };
    may(Some(&who(caller)), Action::Accept, about)?;
    Ok(found)
}

/// Refuses before any code is looked at what has to do with the caller alone.
fn grown(caller: &Caller) -> Answer<()> {
    if caller.adult {
        Ok(())
    } else {
        Err(Fail::new(Code::AdultsOnly))
    }
}

pub async fn preview(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let write = call.write(&caller, &body).await?;
    grown(&caller)?;
    // Counted like a write, so that codes cannot be tried without end.
    if !write.done {
        store::once(&call.db, &write, call.now, vec![]).await?;
    }
    let asked: Redeem = web::parse(&body)?;
    let code = asked.code.to_ascii_uppercase();
    let found = offer(call, &caller, &code).await?;
    reply::json(&Invitation {
        code,
        from: Person {
            id: found.trainer_id,
            handle: found.handle,
            name: found.name,
        },
        expires_at: found.expires_at,
    })
}

pub async fn accept(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let write = call.write(&caller, &body).await?;
    if !write.done {
        let asked: Accept = web::parse(&body)?;
        grown(&caller)?;
        has_name(call, &caller.id).await?;
        // "From today": the start of the phone's day, whichever time zone it is in.
        if !(call.now - 36 * 3_600_000..=call.now + 300_000).contains(&asked.from_ms) {
            return Err(Fail::saying(Code::BadRequest, "The time is not valid"));
        }
        let code = asked.code.to_ascii_uppercase();
        offer(call, &caller, &code).await?;
        let n = call.order_number()?;
        let sharing = asked.sharing;
        // The invitation and the blocks are looked at again by the statement itself.
        let query = "INSERT INTO coaching (client_id, trainer_id, n, from_ms, history, weight, notes)
                     SELECT ?1, i.trainer_id, ?2, ?3, ?4, ?5, ?6 FROM coach_invites i
                     WHERE i.code = ?7 AND i.expires_at > ?8 AND i.trainer_id <> ?1
                     AND (i.client_id IS NULL OR i.client_id = ?1)
                     AND NOT EXISTS (SELECT 1 FROM blocks WHERE account_id = ?1 AND other_id = i.trainer_id)
                     AND NOT EXISTS (SELECT 1 FROM blocks WHERE account_id = i.trainer_id AND other_id = ?1)";
        let insert = sql!(
            &call.db,
            query,
            caller.id,
            n,
            asked.from_ms,
            i64::from(sharing.history),
            i64::from(sharing.weight),
            i64::from(sharing.notes),
            code,
            call.now
        )?;
        let used = "DELETE FROM coach_invites WHERE code = ?1
                    AND EXISTS (SELECT 1 FROM coaching WHERE client_id = ?2 AND n = ?3)";
        let used = sql!(&call.db, used, code, caller.id, n)?;
        let kept = "DELETE FROM coach_kept WHERE client_id = ?1
                    AND trainer_id = (SELECT trainer_id FROM coaching WHERE client_id = ?1)";
        let kept = sql!(&call.db, kept, caller.id)?;
        store::once(&call.db, &write, call.now, vec![insert, used, kept])
            .await
            .map_err(|e| {
                if e.is_taken("coaching.client_id") {
                    Fail::saying(Code::TooMany, "You have a trainer already")
                } else {
                    e
                }
            })?;
    }
    let found = state(call, &caller).await?;
    if found.trainer.is_none() {
        return Err(Fail::new(Code::NotFound));
    }
    reply::json(&found)
}

#[derive(Deserialize)]
struct Named {
    id: String,
    handle: Option<String>,
    name: String,
}

impl Named {
    fn person(self) -> Person {
        Person {
            id: self.id,
            handle: self.handle,
            name: self.name,
        }
    }
}

#[derive(Deserialize)]
struct InvitedRow {
    code: String,
    expires_at: i64,
    #[serde(flatten)]
    from: Named,
}

#[derive(Deserialize)]
struct KeptRow {
    n: i64,
    #[serde(flatten)]
    trainer: Named,
}

async fn state(call: &Call, caller: &Caller) -> Answer<MyCoaching> {
    let trainer = match relation(call, &caller.id).await? {
        None => None,
        Some(found) => {
            let query = "SELECT id, handle, name FROM accounts WHERE id = ?1";
            let named: Option<Named> = store::one(sql!(&call.db, query, found.trainer_id)?).await?;
            named.map(|named| Trainer {
                relation: found.n.to_string(),
                person: named.person(),
                from_ms: found.from_ms,
                sharing: found.sharing(),
            })
        }
    };
    let query = include_str!("queries/coach_invited.sql");
    let invites: Vec<InvitedRow> = if caller.adult {
        store::all(sql!(&call.db, query, caller.id, call.now)?).await?
    } else {
        Vec::new()
    };
    let query = include_str!("queries/coach_kept_by.sql");
    let kept: Vec<KeptRow> = store::all(sql!(&call.db, query, caller.id)?).await?;
    Ok(MyCoaching {
        trainer,
        invites: invites
            .into_iter()
            .map(|row| Invitation {
                code: row.code,
                from: row.from.person(),
                expires_at: row.expires_at,
            })
            .collect(),
        kept: kept
            .into_iter()
            .map(|row| Kept {
                relation: row.n.to_string(),
                person: row.trainer.person(),
            })
            .collect(),
    })
}

pub async fn mine(call: &mut Call) -> Answer {
    let caller = people::own(call).await?;
    reply::json(&state(call, &caller).await?)
}

/// Refuses what was meant for another relation than the one there is.
fn same(found: &Relation, relation: &str) -> Answer<()> {
    if found.n.to_string() == relation {
        Ok(())
    } else {
        Err(Fail::new(Code::NotFound))
    }
}

/// The client ends it. Like everything that only takes away, the day's limit never stops it.
pub async fn leave(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let write = call.write_to_end(&caller, &body).await?;
    if !write.done {
        let end: End = web::parse(&body)?;
        // Without one there is nothing to end, and nothing is written.
        if relation(call, &caller.id).await?.is_some() {
            let found = allowed(call, &caller, &caller.id, Action::AsClient).await?;
            same(&found, &end.relation)?;
            let mut statements = Vec::new();
            if end.keep {
                let query = "INSERT OR REPLACE INTO coach_kept (client_id, trainer_id, n)
                             SELECT client_id, trainer_id, n FROM coaching WHERE client_id = ?1 AND n = ?2";
                statements.push(sql!(&call.db, query, caller.id, found.n)?);
            }
            let query = "DELETE FROM coaching WHERE client_id = ?1 AND n = ?2";
            statements.push(sql!(&call.db, query, caller.id, found.n)?);
            store::once(&call.db, &write, call.now, statements).await?;
        }
    }
    reconcile(&call.env, &call.db).await;
    reply::done()
}

/// A client takes back the leave to keep a copy.
pub async fn forget(call: &mut Call, trainer: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write_to_end(&caller, b"").await?;
    if !write.done {
        let query = "SELECT count(*) AS n FROM coach_kept WHERE client_id = ?1 AND trainer_id = ?2";
        if store::number(sql!(&call.db, query, caller.id, trainer)?).await? != 0 {
            let query = "DELETE FROM coach_kept WHERE client_id = ?1 AND trainer_id = ?2";
            let delete = sql!(&call.db, query, caller.id, trainer)?;
            store::once(&call.db, &write, call.now, vec![delete]).await?;
        }
    }
    reply::done()
}

/// The trainer ends it.
pub async fn drop_client(call: &mut Call, client: &str) -> Answer {
    let caller = session::required(call).await?;
    let write = call.write_to_end(&caller, b"").await?;
    if !write.done {
        let found = allowed(call, &caller, client, Action::AsTrainer).await?;
        let query = "DELETE FROM coaching WHERE client_id = ?1 AND n = ?2";
        let delete = sql!(&call.db, query, found.client_id, found.n)?;
        store::once(&call.db, &write, call.now, vec![delete]).await?;
    }
    reconcile(&call.env, &call.db).await;
    reply::done()
}

pub async fn share(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let body = call.body(1024).await?;
    let asked: Share = web::parse(&body)?;
    let before = allowed(call, &caller, &caller.id, Action::AsClient).await?;
    let (old, new) = (before.sharing(), asked.sharing);
    // Sharing less is never stopped by the day's limit. Sharing more counts.
    let more =
        (new.history && !old.history) || (new.weight && !old.weight) || (new.notes && !old.notes);
    let write = if more {
        call.write(&caller, &body).await?
    } else {
        call.write_to_end(&caller, &body).await?
    };
    if !write.done {
        same(&before, &asked.relation)?;
        if old != new {
            let query = "UPDATE coaching SET history = ?3, weight = ?4, notes = ?5, rev = rev + 1
                         WHERE client_id = ?1 AND n = ?2 AND (history <> ?3 OR weight <> ?4 OR notes <> ?5)";
            let update = sql!(
                &call.db,
                query,
                caller.id,
                before.n,
                i64::from(new.history),
                i64::from(new.weight),
                i64::from(new.notes)
            )?;
            store::once(&call.db, &write, call.now, vec![update]).await?;
        }
    }
    // What is no longer shared goes now, and also when this is sent again.
    let found = allowed(call, &caller, &caller.id, Action::AsClient).await?;
    let response = ask_object(
        call,
        &found.client_id,
        "read?since=0",
        &found.head(false),
        None,
    )
    .await?;
    keep_summary(call, &found, &response).await?;
    reply::json(&state(call, &caller).await?)
}

/// One call to the client's object. What it refuses is passed on as it says it.
async fn ask_object(
    call: &Call,
    client: &str,
    op: &str,
    head: &Head,
    body: Option<&[u8]>,
) -> Answer<Response> {
    let response = send(&call.env, client, op, head, body).await?;
    match response.status_code() {
        200 => Ok(response),
        // It ended on the way.
        410 => Err(Fail::new(Code::NotFound)),
        _ => {
            let mut response = response;
            match response.json::<brawno_api::Error>().await {
                Ok(e) => Err(Fail::saying(e.error.code, e.error.message)),
                // Such as a change of sharing that overtook it: it can be sent again.
                Err(_) => Err(Fail::internal("the object refused")),
            }
        }
    }
}

async fn send(
    env: &Env,
    client: &str,
    op: &str,
    head: &Head,
    body: Option<&[u8]>,
) -> Answer<Response> {
    let mut init = RequestInit::new();
    init.with_method(Method::Post);
    if let Some(body) = body {
        init.with_body(Some(Uint8Array::from(body).into()));
    }
    let request = Request::new_with_init(&format!("http://coach/{op}"), &init)?;
    let head = serde_json::to_string(head).map_err(Fail::internal)?;
    let mut request = request;
    request.headers_mut()?.set("x-head", &head)?;
    let object = env
        .durable_object("COACH")?
        .id_from_name(client)?
        .get_stub()?;
    Ok(object.fetch_with_request(request).await?)
}

/// Writes to the object, and keeps the trainer's list up to date.
async fn write_object(
    call: &Call,
    found: &Relation,
    op: &str,
    trainer: bool,
    body: &[u8],
) -> Answer {
    let response = ask_object(call, &found.client_id, op, &found.head(trainer), Some(body)).await?;
    keep_summary(call, found, &response).await?;
    from_object(response)
}

/// The summary the object worked out, into the trainer's list. Written only when it changed. Should
/// this fail, the phone sends again and it is put right.
async fn keep_summary(call: &Call, found: &Relation, response: &Response) -> Answer<()> {
    let summary = response.headers().get("x-summary")?.unwrap_or_default();
    let summary: Listed = serde_json::from_str(&summary).map_err(Fail::internal)?;
    let query = "UPDATE coaching SET last_ms = ?3, week_of = ?4, planned = ?5, done = ?6
                 WHERE client_id = ?1 AND n = ?2
                 AND (last_ms IS NOT ?3 OR week_of IS NOT ?4 OR planned <> ?5 OR done <> ?6)";
    sql!(
        &call.db,
        query,
        found.client_id,
        found.n,
        summary.last_ms,
        summary.week_of,
        summary.planned,
        summary.done
    )?
    .run()
    .await?;
    Ok(())
}

/// The object's answer as it is, without its headers for the Worker and without reading it here.
fn from_object(response: Response) -> Answer {
    let (_, body) = response.into_parts();
    let answer = Response::from_body(body)?;
    answer.headers().set("Content-Type", "application/json")?;
    Ok(answer)
}

/// The body of a write to a store: meant for this relation, and counted against the day.
async fn counted(call: &mut Call, caller: &Caller, found: &Relation) -> Answer<Vec<u8>> {
    type Items = Vec<serde::de::IgnoredAny>;
    // Each line of a note on a planned exercise is marked in the store: an item of its own.
    #[derive(Deserialize, Default)]
    struct Noted {
        #[serde(default)]
        notes: String,
    }
    #[derive(Deserialize, Default)]
    struct Holds {
        #[serde(default)]
        exercises: Vec<Noted>,
    }
    #[derive(Deserialize, Default)]
    struct Planned {
        #[serde(default)]
        routines: Vec<Holds>,
    }
    #[derive(Deserialize)]
    struct Changed {
        #[serde(default)]
        value: Option<serde_json::Value>,
    }
    #[derive(Deserialize)]
    struct Only {
        relation: String,
        #[serde(default)]
        changes: Vec<Changed>,
        #[serde(default)]
        workouts: Items,
        #[serde(default)]
        removed: Items,
        #[serde(default)]
        weights: Items,
        #[serde(default)]
        unweighed: Items,
        #[serde(default)]
        asks: Items,
    }
    let body = call.body(MAX_SYNC).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let sent: Only = web::parse(&body)?;
    same(found, &sent.relation)?;
    call.count_write(&caller.id).await?;
    let lists = [
        (sent.changes.len(), MAX_CHANGES),
        (sent.workouts.len(), MAX_WORKOUTS),
        (sent.removed.len(), MAX_WORKOUTS),
        (sent.weights.len(), 100),
        (sent.unweighed.len(), 100),
        (sent.asks.len(), MAX_CHANGES),
    ];
    // What the object will refuse anyway is not counted.
    if lists.iter().all(|(length, most)| length <= most) {
        let lines: usize = sent
            .changes
            .iter()
            .filter_map(|c| c.value.as_ref())
            .filter_map(|v| Planned::deserialize(v).ok())
            .flat_map(|p| p.routines)
            .flat_map(|r| r.exercises)
            .map(|e| notes::lines(&e.notes))
            .sum();
        let items: usize = lists.iter().map(|(length, _)| length).sum();
        count_items(call, &caller.id, items + lines.min(notes::PER_REQUEST)).await?;
    }
    Ok(body)
}

pub async fn sync(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let found = allowed(call, &caller, &caller.id, Action::AsClient).await?;
    let body = counted(call, &caller, &found).await?;
    write_object(call, &found, "sync", false, &body).await
}

/// Refuses a request that would take the day past [`ITEMS_A_DAY`].
async fn count_items(call: &Call, account: &str, items: usize) -> Answer<()> {
    if items == 0 {
        return Ok(());
    }
    let query = "INSERT INTO coach_sent (key, day, items)
                 SELECT key, ?2, ?3 FROM sign_ins WHERE account_id = ?1 LIMIT 1
                 ON CONFLICT (key) DO UPDATE SET day = excluded.day, items = excluded.items
                   + CASE WHEN coach_sent.day = excluded.day THEN coach_sent.items ELSE 0 END
                 WHERE coach_sent.day <> excluded.day OR coach_sent.items + excluded.items <= ?4
                 RETURNING items AS n";
    let counted = sql!(
        &call.db,
        query,
        account,
        call.day(),
        items as i64,
        ITEMS_A_DAY
    )?;
    if store::number(counted).await? == 0 {
        return Err(Fail::daily_limit((call.day() + 1) * 86_400_000));
    }
    Ok(())
}

pub async fn plan(call: &mut Call, client: &str) -> Answer {
    let caller = session::required(call).await?;
    let found = allowed(call, &caller, client, Action::AsTrainer).await?;
    let body = counted(call, &caller, &found).await?;
    write_object(call, &found, "plan", true, &body).await
}

async fn read(call: &Call, found: &Relation, op: &str, trainer: bool) -> Answer {
    let response = ask_object(call, &found.client_id, op, &found.head(trainer), None).await?;
    from_object(response)
}

fn number(call: &Call, name: &str) -> Answer<i64> {
    match call.query(name)? {
        None => Ok(0),
        Some(text) => Ok(text
            .parse::<i64>()
            .map_err(|_| Fail::new(Code::BadRequest))?
            .clamp(0, MOST_EXACT)),
    }
}

pub async fn training(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    let found = allowed(call, &caller, &caller.id, Action::AsClient).await?;
    let op = format!("read?since={}", number(call, "since")?);
    read(call, &found, &op, false).await
}

pub async fn client_training(call: &mut Call, client: &str) -> Answer {
    let caller = session::required(call).await?;
    let found = allowed(call, &caller, client, Action::AsTrainer).await?;
    let op = format!("read?since={}", number(call, "since")?);
    read(call, &found, &op, true).await
}

pub async fn client_workouts(call: &mut Call, client: &str) -> Answer {
    let caller = session::required(call).await?;
    let found = allowed(call, &caller, client, Action::AsTrainer).await?;
    let op = format!("workouts?after={}", number(call, "after")?);
    read(call, &found, &op, true).await
}

#[derive(Deserialize)]
struct ClientRow {
    n: i64,
    client_id: String,
    handle: Option<String>,
    name: String,
    from_ms: i64,
    history: i64,
    weight: i64,
    notes: i64,
    last_ms: Option<i64>,
    week_of: Option<String>,
    planned: u8,
    done: u8,
}

#[derive(Deserialize)]
struct Number {
    n: i64,
}

/// Kept copies told in one page.
const KEPT: usize = 100;

pub async fn clients(call: &mut Call) -> Answer {
    let caller = people::own(call).await?;
    // Where the clients and the kept copies each are.
    let cursor = call.query("cursor")?;
    let [after, kept_after] = check::cursor(cursor.as_deref().or(Some("0.0")))?;
    let query = include_str!("queries/coach_clients.sql");
    let rows: Vec<ClientRow> = store::all(sql!(&call.db, query, caller.id, after)?).await?;
    let last = rows.last().map_or(after, |r| r.n);
    let page = store::page(
        rows,
        |r| r.n.to_string(),
        |r| Client {
            relation: r.n.to_string(),
            person: Person {
                id: r.client_id,
                handle: r.handle,
                name: r.name,
            },
            from_ms: r.from_ms,
            sharing: Sharing {
                history: r.history != 0,
                weight: r.weight != 0,
                notes: r.notes != 0,
            },
            summary: Summary {
                last_trained: r.last_ms,
                week_of: r.week_of,
                planned: r.planned,
                done: r.done,
            },
        },
    );
    let query = include_str!("queries/coach_kept_of.sql");
    let mut kept: Vec<Number> = store::all(sql!(&call.db, query, caller.id, kept_after)?).await?;
    let more_kept = kept.len() > KEPT;
    kept.truncate(KEPT);
    let next = (page.next.is_some() || more_kept).then(|| {
        // A list that has ended gives nothing more.
        let after = match &page.next {
            Some(next) => next.clone(),
            None => last.to_string(),
        };
        format!("{after}.{}", kept.last().map_or(kept_after, |k| k.n))
    });
    reply::json(&Clients {
        items: page.items,
        next,
        kept: kept.into_iter().map(|k| k.n.to_string()).collect(),
        active: own_row(call, &caller.id).await?.clients,
    })
}

/// What blocking ends between two people: coaching either way, invitations and leave to keep.
pub fn part(db: &D1Database, me: &str, other: &str) -> Answer<Vec<D1PreparedStatement>> {
    ["coaching", "coach_invites", "coach_kept"]
        .iter()
        .map(|table| {
            let query = format!(
                "DELETE FROM {table} WHERE (trainer_id = ?1 AND client_id = ?2)
                 OR (trainer_id = ?2 AND client_id = ?1)"
            );
            sql!(db, &query, me, other)
        })
        .collect()
}

/// Empties the stores of relations that have ended. What fails stays noted, for the next time.
pub async fn reconcile(env: &Env, db: &D1Database) {
    if let Err(fail) = wipe(env, db).await {
        fail.log("coach wipe");
    }
}

#[derive(Deserialize)]
struct Over {
    client_id: String,
    n: i64,
}

async fn wipe(env: &Env, db: &D1Database) -> Answer<()> {
    // Well under what one request may ask of others on the free plan. In no fixed order, so that
    // those which fail cannot keep the rest waiting.
    let query = "SELECT client_id, n FROM coach_wipe ORDER BY random() LIMIT 20";
    let over: Vec<Over> = store::all(sql!(db, query)?).await?;
    for over in over {
        if let Err(fail) = empty(env, db, &over).await {
            fail.log("coach wipe");
        }
    }
    Ok(())
}

async fn empty(env: &Env, db: &D1Database, over: &Over) -> Answer<()> {
    let head = Head {
        n: over.n,
        rev: 0,
        from_ms: 0,
        history: false,
        weight: false,
        notes: false,
        trainer: false,
    };
    let response = send(env, &over.client_id, "end", &head, None).await?;
    if response.status_code() != 200 {
        return Err(Fail::internal("the object refused"));
    }
    // A later end noted meanwhile stays.
    let done = "DELETE FROM coach_wipe WHERE client_id = ?1 AND n <= ?2";
    sql!(db, done, over.client_id, over.n)?.run().await?;
    Ok(())
}

/// The daily job.
pub async fn clean(env: &Env, db: &D1Database, now: i64) {
    let query = include_str!("queries/coach_expired.sql");
    let expired = async {
        sql!(db, query, now)?.run().await?;
        Ok::<_, Fail>(())
    };
    if let Err(fail) = expired.await {
        fail.log("daily job: invitations");
    }
    let old = async {
        let query = include_str!("queries/coach_sent_old.sql");
        sql!(db, query, now / 86_400_000)?.run().await?;
        Ok::<_, Fail>(())
    };
    if let Err(fail) = old.await {
        fail.log("daily job: items sent");
    }
    reconcile(env, db).await;
}
