//! One team workout: a Durable Object that passes on what each phone says about its own workout. The
//! Worker has checked who is asking before anything reaches it.
//!
//! It hibernates between messages, so all it knows is in its storage (`team`, `m:<account>`,
//! `out:<account>`) and in what is attached to each socket.
use brawno_api::{
    team::{
        Cheer, FromPhone, FromService, Member, State as Shared, Why, MAX_MESSAGE, OTHER, VERSION,
    },
    Code,
};
use serde::{Deserialize, Serialize};
use worker::{
    durable_object, js_sys, wasm_bindgen, worker_sys, Date, DurableObject, Env, Method, Request,
    Response, Result, State, WebSocket, WebSocketIncomingMessage, WebSocketPair,
};

use crate::catalog;

/// What a member may send in one session, so that no account can use up what may be written in a day.
const UPDATES: u32 = 600;
const CHEERS: u32 = 20;
/// Messages a socket may send in ten seconds.
const BURST: u32 = 60;

// Web socket close codes.
const NOT_TEXT: u16 = 1003;
const OVER: u16 = 1000;
const TOO_FAST: u16 = 1008;
const TOO_BIG: u16 = 1009;
const REPLACED: u16 = 4000;
const GONE: u16 = 4001;

/// What a new session is made of.
#[derive(Serialize, Deserialize)]
pub struct Start {
    pub id: String,
    pub host: Option<String>,
    pub ends_at: i64,
    pub plan: fit_plan::Plan,
}

#[derive(Default, Serialize, Deserialize)]
struct Kept {
    name: String,
    handle: Option<String>,
    n: i64,
    state: Shared,
    updates: u32,
    cheer_n: i64,
    cheers: u32,
}

#[derive(Serialize, Deserialize)]
struct Socket {
    account: String,
    /// Tells apart two sockets of one account.
    conn: f64,
    hello: bool,
    /// Another socket of the account took its place, or the account is gone.
    closed: bool,
    since: i64,
    sent: u32,
}

fn now() -> i64 {
    Date::now().as_millis() as i64
}

fn say(ws: &WebSocket, message: &FromService) {
    // A socket that is just going away: its phone gets everything when it returns.
    let _ = ws.send(message);
}

fn refuse(ws: &WebSocket, code: Code) {
    say(ws, &FromService::Error { code });
}

fn close(ws: &WebSocket, code: u16) {
    let _ = ws.close(Some(code), None::<String>);
}

/// Whether what a phone says is possible. There is no free text in it: it would be a chat.
fn possible(state: &Shared, start: &Start) -> bool {
    let known = |id: &str| {
        id == OTHER
            || catalog::is_timed(id).is_some()
            || start.plan.exercises.iter().any(|own| own.id == id)
    };
    let within = |v: Option<i64>, most: i64| v.is_none_or(|v| (0..=most).contains(&v));
    let sets = state.exercises.iter().map(|e| e.sets.len()).sum::<usize>();
    state.exercise < 100
        && state.set < 100
        && state.of <= 100
        && state.doing.as_deref().is_none_or(known)
        && within(state.rest_until, start.ends_at + 3_600_000)
        && state.exercises.len() <= 40
        && sets <= 200
        && state.exercises.iter().all(|e| {
            e.slot < 100
                && e.swapped.as_deref().is_none_or(known)
                && e.sets.iter().all(|s| {
                    s.set < 100
                        && within(s.weight_g, 2_000_000)
                        && within(s.reps, 10_000)
                        && within(s.seconds, 86_400)
                        && within(s.metres, 1_000_000)
                })
        })
}

#[durable_object]
pub struct Team {
    ctx: State,
    env: Env,
}

impl Team {
    async fn start(&self) -> Result<Option<Start>> {
        self.ctx.storage().get("team").await
    }

    async fn kept(&self, account: &str) -> Result<Option<Kept>> {
        self.ctx.storage().get(&format!("m:{account}")).await
    }

    async fn keep(&self, account: &str, kept: &Kept) -> Result<()> {
        self.ctx.storage().put(&format!("m:{account}"), kept).await
    }

    /// The sockets still in use.
    fn sockets(&self) -> Vec<(WebSocket, Socket)> {
        let open = |ws: WebSocket| {
            let socket = ws.deserialize_attachment::<Socket>().ok().flatten()?;
            (!socket.closed).then_some((ws, socket))
        };
        self.ctx
            .get_websockets()
            .into_iter()
            .filter_map(open)
            .collect()
    }

    /// Sends to everyone who has said hello, except one account.
    fn broadcast(&self, message: &FromService, except: &str) {
        for (ws, socket) in self.sockets() {
            if socket.hello && socket.account != except {
                say(&ws, message);
            }
        }
    }

    fn member(&self, account: &str, kept: Kept) -> Member {
        let here = self
            .sockets()
            .iter()
            .any(|(_, s)| s.hello && s.account == account);
        Member {
            id: account.to_string(),
            name: kept.name,
            handle: kept.handle,
            here,
            n: kept.n,
            state: kept.state,
        }
    }

    async fn members(&self) -> Result<Vec<Member>> {
        let options = worker::ListOptions::new().prefix("m:");
        let found = self.ctx.storage().list_with_options(options).await?;
        let mut members = Vec::new();
        for entry in found.entries() {
            let entry: js_sys::Array = entry?.into();
            let account = entry.get(0).as_string().unwrap_or_default();
            let kept: Kept = serde_wasm_bindgen::from_value(entry.get(1))?;
            members.push(self.member(&account[2..], kept));
        }
        Ok(members)
    }

    /// A new socket for an account that the Worker let through.
    async fn open(&self, account: &str) -> Result<Response> {
        let gone = || Response::error("gone", 404);
        let Some(start) = self.start().await? else {
            return gone();
        };
        let out: Option<bool> = self.ctx.storage().get(&format!("out:{account}")).await?;
        if start.ends_at <= now() || out.is_some() {
            return gone();
        }
        #[derive(Deserialize)]
        struct Named {
            name: String,
            handle: Option<String>,
        }
        let query = "SELECT name, handle FROM accounts WHERE id = ?1";
        let named = self.env.d1("DB")?.prepare(query).bind(&[account.into()])?;
        let Some(named) = named.first::<Named>(None).await? else {
            return gone();
        };
        let kept = self.kept(account).await?;
        let same = |k: &Kept| k.name == named.name && k.handle == named.handle;
        if !kept.as_ref().is_some_and(same) {
            let mut kept = kept.unwrap_or_default();
            (kept.name, kept.handle) = (named.name, named.handle);
            self.keep(account, &kept).await?;
        }

        for (ws, mut socket) in self.sockets() {
            if socket.account == account {
                socket.closed = true;
                ws.serialize_attachment(&socket)?;
                close(&ws, REPLACED);
            }
        }
        let pair = WebSocketPair::new()?;
        self.ctx
            .accept_websocket_with_tags(&pair.server, &[account]);
        pair.server.serialize_attachment(&Socket {
            account: account.to_string(),
            conn: js_sys::Math::random(),
            hello: false,
            closed: false,
            since: 0,
            sent: 0,
        })?;
        Response::from_websocket(pair.client)
    }

    /// Takes someone out. `why` is all the others learn.
    async fn drop_member(&self, account: &str, why: Why) -> Result<()> {
        let message = FromService::Gone {
            id: account.to_string(),
            why,
        };
        for (ws, mut socket) in self.sockets() {
            if socket.account == account {
                say(&ws, &message);
                socket.closed = true;
                ws.serialize_attachment(&socket)?;
                close(&ws, GONE);
            }
        }
        self.ctx.storage().delete(&format!("m:{account}")).await?;
        self.broadcast(&message, account);
        Ok(())
    }

    /// Tells everyone and deletes everything.
    async fn end(&self) -> Result<()> {
        for (ws, mut socket) in self.sockets() {
            say(&ws, &FromService::Ended);
            socket.closed = true;
            ws.serialize_attachment(&socket)?;
            close(&ws, OVER);
        }
        self.ctx.storage().delete_alarm().await?;
        self.ctx.storage().delete_all().await
    }

    async fn heard(&self, ws: &WebSocket, mut socket: Socket, text: &str) -> Result<()> {
        let now = now();
        if now - socket.since >= 10_000 {
            (socket.since, socket.sent) = (now, 0);
        }
        socket.sent += 1;
        if socket.sent > BURST {
            socket.closed = true;
            ws.serialize_attachment(&socket)?;
            close(ws, TOO_FAST);
            return Ok(());
        }
        ws.serialize_attachment(&socket)?;

        let Ok(message) = serde_json::from_str::<FromPhone>(text) else {
            refuse(ws, Code::BadRequest);
            return Ok(());
        };
        let account = socket.account.clone();
        let (Some(start), Some(mut kept)) = (self.start().await?, self.kept(&account).await?)
        else {
            return Ok(());
        };
        if start.ends_at <= now {
            return self.end().await;
        }
        match message {
            FromPhone::Hello { v } => {
                if v < 1 {
                    refuse(ws, Code::BadRequest);
                    return Ok(());
                }
                socket.hello = true;
                ws.serialize_attachment(&socket)?;
                say(
                    ws,
                    &FromService::Welcome {
                        v: VERSION,
                        you: account.clone(),
                        host: start.host,
                        now,
                        ends_at: start.ends_at,
                        plan: Box::new(start.plan),
                        members: self.members().await?,
                    },
                );
                let member = self.member(&account, kept);
                self.broadcast(&FromService::Member { member }, &account);
            }
            FromPhone::Unknown => {}
            _ if !socket.hello => refuse(ws, Code::BadRequest),
            FromPhone::Update { n, mut state } => {
                // Already known, or older than what is known.
                if n <= kept.n {
                    return Ok(());
                }
                if !possible(&state, &start) {
                    refuse(ws, Code::BadRequest);
                    return Ok(());
                }
                if kept.updates >= UPDATES {
                    refuse(ws, Code::TooMany);
                    return Ok(());
                }
                if state.hide_weights {
                    for set in state.exercises.iter_mut().flat_map(|e| &mut e.sets) {
                        set.weight_g = None;
                    }
                }
                (kept.n, kept.state, kept.updates) = (n, state, kept.updates + 1);
                self.keep(&account, &kept).await?;
                let member = self.member(&account, kept);
                self.broadcast(&FromService::Member { member }, &account);
            }
            FromPhone::Cheer { n, to, cheer } => {
                if n <= kept.cheer_n || cheer == Cheer::Unknown {
                    return Ok(());
                }
                if kept.cheers >= CHEERS {
                    refuse(ws, Code::TooMany);
                    return Ok(());
                }
                (kept.cheer_n, kept.cheers) = (n, kept.cheers + 1);
                self.keep(&account, &kept).await?;
                let message = FromService::Cheer {
                    from: account.clone(),
                    cheer,
                };
                for (other, theirs) in self.sockets() {
                    let meant = to.as_ref().is_none_or(|to| *to == theirs.account);
                    if theirs.hello && theirs.account != account && meant {
                        say(&other, &message);
                    }
                }
            }
        }
        Ok(())
    }
}

impl DurableObject for Team {
    fn new(ctx: State, env: Env) -> Self {
        // Answered without waking the object.
        if let Ok(pair) = worker_sys::WebSocketRequestResponsePair::new("ping", "pong") {
            ctx.set_websocket_auto_response(&pair);
        }
        Team { ctx, env }
    }

    async fn fetch(&self, mut req: Request) -> Result<Response> {
        let url = req.url()?;
        let asked = |name: &str| {
            let found = url.query_pairs().find(|(n, _)| n == name);
            found.map(|(_, v)| v.into_owned()).unwrap_or_default()
        };
        let account = asked("account");
        match (req.method(), url.path()) {
            (Method::Get, "/socket") => {
                let account = req.headers().get("X-Account")?.unwrap_or_default();
                return self.open(&account).await;
            }
            (Method::Post, "/start") => {
                let start: Start = req.json().await?;
                self.ctx.storage().put("team", &start).await?;
                let after = std::time::Duration::from_millis((start.ends_at - now()).max(0) as u64);
                self.ctx.storage().set_alarm(after).await?;
            }
            (Method::Get, "/plan") => {
                return match self.start().await? {
                    Some(start) => Response::from_json(&start.plan),
                    None => Response::error("gone", 404),
                };
            }
            (Method::Post, "/remove") => {
                if self.start().await?.is_some() {
                    let out = format!("out:{account}");
                    self.ctx.storage().put(&out, true).await?;
                    self.drop_member(&account, Why::Removed).await?;
                }
            }
            (Method::Post, "/leave") => {
                if let Some(mut start) = self.start().await? {
                    if asked("deleted") == "true" && start.host.as_ref() == Some(&account) {
                        start.host = None;
                        self.ctx.storage().put("team", &start).await?;
                    }
                    self.drop_member(&account, Why::Left).await?;
                }
            }
            (Method::Post, "/end") => self.end().await?,
            _ => return Response::error("not found", 404),
        }
        Response::empty()
    }

    async fn alarm(&self) -> Result<Response> {
        if let Some(start) = self.start().await? {
            // First, so that an alarm that fails here is tried again with everything still there.
            let query = "DELETE FROM teams WHERE id = ?1";
            let db = self.env.d1("DB")?;
            db.prepare(query).bind(&[start.id.into()])?.run().await?;
        }
        self.end().await?;
        Response::empty()
    }

    async fn websocket_message(
        &self,
        ws: WebSocket,
        message: WebSocketIncomingMessage,
    ) -> Result<()> {
        let Some(socket) = ws.deserialize_attachment::<Socket>()? else {
            return Ok(());
        };
        if socket.closed {
            return Ok(());
        }
        let refused = match &message {
            WebSocketIncomingMessage::Binary(_) => Some(NOT_TEXT),
            WebSocketIncomingMessage::String(text) if text.len() > MAX_MESSAGE => Some(TOO_BIG),
            WebSocketIncomingMessage::String(_) => None,
        };
        if let Some(code) = refused {
            close(&ws, code);
            return Ok(());
        }
        match message {
            WebSocketIncomingMessage::String(text) => self.heard(&ws, socket, &text).await,
            WebSocketIncomingMessage::Binary(_) => Ok(()),
        }
    }

    async fn websocket_close(
        &self,
        ws: WebSocket,
        _code: usize,
        _reason: String,
        _clean: bool,
    ) -> Result<()> {
        close(&ws, OVER);
        let Some(mut socket) = ws.deserialize_attachment::<Socket>()? else {
            return Ok(());
        };
        if socket.closed || !socket.hello {
            return Ok(());
        }
        socket.closed = true;
        ws.serialize_attachment(&socket)?;
        if let Some(kept) = self.kept(&socket.account).await? {
            let member = self.member(&socket.account, kept);
            self.broadcast(&FromService::Member { member }, &socket.account);
        }
        Ok(())
    }

    async fn websocket_error(&self, ws: WebSocket, _error: worker::Error) -> Result<()> {
        DurableObject::websocket_close(self, ws, 1006, String::new(), false).await
    }
}
