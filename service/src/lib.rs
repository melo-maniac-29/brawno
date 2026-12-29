//! Brawno's online service: a Cloudflare Worker with a D1 database. See README.md.
//!
//! Who may do what is decided in [`may`]. What the phone sends is checked in [`check`].

mod card;
mod catalog;
pub mod check;
mod google;
pub mod may;
mod page;
mod people;
mod plans;
mod reply;
mod room;
mod session;
mod store;
mod team;
mod web;

use brawno_api::Code;
use worker::{event, Context, Env, Method, Request, Response, ScheduleContext, ScheduledEvent};

use crate::{
    reply::{Answer, Fail},
    web::Call,
};

#[event(fetch)]
async fn fetch(req: Request, env: Env, _ctx: Context) -> worker::Result<Response> {
    // What the log calls this request. Never the path: it can hold a handle, and the query a search.
    let mut name = "unknown";
    match route(req, env, &mut name).await {
        Ok(response) => Ok(response),
        Err(fail) => fail.respond(name),
    }
}

/// The daily job (`triggers` in wrangler.jsonc).
#[event(scheduled)]
async fn scheduled(_event: ScheduledEvent, env: Env, _ctx: ScheduleContext) {
    match env.d1("DB") {
        Ok(db) => {
            let now = web_sys::js_sys::Date::now() as i64;
            session::clean(&db, now).await;
            if let Err(fail) = team::sweep(&env, &db, now).await {
                fail.log("daily job: teams");
            }
        }
        Err(e) => Fail::from(e).log("daily job"),
    }
}

async fn route(req: Request, env: Env, name: &mut &'static str) -> Answer {
    use Method::{Delete, Get, Post, Put};
    let path = req.path();
    let method = req.method();
    let mut call = Call::new(req, env)?;
    call.limit("LIMIT_ADDRESS", &call.address()).await?;
    let parts: Vec<&str> = path.split('/').skip(1).collect();

    macro_rules! to {
        ($label:literal, $handler:expr) => {{
            *name = $label;
            $handler.await
        }};
    }
    match (method, parts.as_slice()) {
        (Post, ["v1", "nonces"]) => to!("POST nonces", session::nonce(&mut call)),
        (Post, ["v1", "sessions"]) => to!("POST sessions", session::sign_in(&mut call)),
        (Delete, ["v1", "sessions", "current"]) => {
            to!("DELETE session", session::sign_out(&mut call))
        }
        (Delete, ["v1", "sessions"]) => {
            to!("DELETE sessions", session::sign_out_everywhere(&mut call))
        }
        (Get, ["v1", "me"]) => to!("GET me", people::me(&mut call)),
        (Delete, ["v1", "me"]) => to!("DELETE me", people::delete_me(&mut call)),
        (Put, ["v1", "me", "profile"]) => to!("PUT profile", people::edit_profile(&mut call)),
        (Get, ["v1", "me", "following"]) => to!("GET following", people::following(&mut call)),
        (Get, ["v1", "me", "followers"]) => to!("GET followers", people::followers(&mut call)),
        (Get, ["v1", "me", "blocks"]) => to!("GET blocks", people::blocked(&mut call)),
        (Get, ["v1", "me", "plans"]) => to!("GET my plans", plans::mine(&mut call)),
        (Get, ["v1", "profiles", handle]) => to!("GET profile", people::profile(&mut call, handle)),
        (Get, ["v1", "profiles", handle, "plans"]) => {
            to!("GET profile plans", plans::theirs(&mut call, handle))
        }
        (Put, ["v1", "follows", id]) => to!("PUT follow", people::follow(&mut call, id)),
        (Delete, ["v1", "follows", id]) => to!("DELETE follow", people::unfollow(&mut call, id)),
        (Put, ["v1", "blocks", id]) => to!("PUT block", people::block(&mut call, id)),
        (Delete, ["v1", "blocks", id]) => to!("DELETE block", people::unblock(&mut call, id)),
        (Get, ["p", id]) => to!("GET shared", plans::shared(&mut call, id)),
        (Get, ["t", code]) => to!("GET invite link", team::shared(code)),
        (Get, ["v1", "plans"]) => to!("GET plans", plans::browse(&mut call)),
        (Get, ["v1", "plans", id]) => to!("GET plan", plans::get(&mut call, id)),
        (Put, ["v1", "plans", id]) => to!("PUT plan", plans::publish(&mut call, id)),
        (Delete, ["v1", "plans", id]) => to!("DELETE plan", plans::take_down(&mut call, id)),
        (Post, ["v1", "plans", id, "use"]) => to!("POST use", plans::count_use(&mut call, id)),
        (Post, ["v1", "reports"]) => to!("POST report", plans::report(&mut call)),
        (Post, ["v1", "teams"]) => to!("POST team", team::start(&mut call)),
        (Post, ["v1", "teams", "join"]) => to!("POST join", team::join(&mut call)),
        (Post, ["v1", "teams", "look"]) => to!("POST look", team::look(&mut call)),
        (Get, ["v1", "me", "friends"]) => to!("GET friends", people::friends(&mut call)),
        (Get, ["v1", "me", "team"]) => to!("GET my team", team::current(&mut call)),
        (Get, ["v1", "me", "invites"]) => to!("GET invites", team::invites(&mut call)),
        (Delete, ["v1", "me", "invites", id]) => to!("DELETE invite", team::decline(&mut call, id)),
        (Put, ["v1", "teams", id, "invites", account]) => {
            to!("PUT invite", team::invite(&mut call, id, account))
        }
        (Delete, ["v1", "teams", id, "members", account]) => {
            to!("DELETE member", team::take_out(&mut call, id, account))
        }
        (Delete, ["v1", "teams", id]) => to!("DELETE team", team::end(&mut call, id)),
        (Get, ["v1", "teams", id, "socket"]) => to!("GET socket", team::socket(&mut call, id)),
        _ => Err(Fail::new(Code::NotFound)),
    }
}
