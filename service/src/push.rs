//! Messages through Google (Firebase Cloud Messaging, HTTP v1). A message is a kind and nothing
//! else; the phone makes the words. They are sent after the answer has gone,
//! so sending never holds up or fails what caused it.
//!
//! Without the secret `FCM_SERVICE_ACCOUNT` (the service account's JSON key) no address is kept,
//! nothing is read for a message and nothing is sent. Neither the key, its token nor an address is
//! ever logged.
use std::cell::RefCell;

use brawno_api::{
    push::{Kind, Register},
    Code,
};
use futures_util::future::join_all;
use serde::Deserialize;
use web_sys::{
    js_sys::{self, Uint8Array},
    wasm_bindgen::{JsCast, JsValue},
    CryptoKey,
};
use worker::{
    wasm_bindgen_futures::JsFuture, D1Database, Env, Fetch, Headers, Method, Request, RequestInit,
    Response,
};

use crate::{
    check,
    reply::{self, Answer, Fail},
    session,
    store::{self, sql},
    web::{self, Call},
};

const SECRET: &str = "FCM_SERVICE_ACCOUNT";
const TOKENS_URL: &str = "https://oauth2.googleapis.com/token";
const SCOPE: &str = "https://www.googleapis.com/auth/firebase.messaging";
/// Phones one account is reached on.
const PHONES: i64 = 5;
/// Connections a request may have open at once.
const AT_ONCE: usize = 6;

/// One thing to tell some people.
pub struct Note {
    kind: Kind,
    /// Who did it. Nobody with a block either way hears of it.
    by: String,
    to: Vec<String>,
}

/// What a message needs to read. A failure means no message, never a failed request.
pub fn or_none<T: Default>(found: Answer<T>) -> T {
    found.unwrap_or_else(|fail| {
        fail.log("message");
        T::default()
    })
}

/// Whether messages are sent at all.
pub fn on(env: &Env) -> bool {
    env.secret(SECRET).is_ok()
}

impl Call {
    /// To be sent once the request is answered.
    pub fn tell(&mut self, kind: Kind, by: &str, mut to: Vec<String>) {
        to.retain(|id| id != by);
        if !to.is_empty() && on(&self.env) {
            self.notes.push(Note {
                kind,
                by: by.to_string(),
                to,
            });
        }
    }
}

/// An installation id as Firebase makes them, with room for other shapes of address.
fn address(text: &str) -> bool {
    (16..=512).contains(&text.len())
        && text
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-' | b':'))
}

/// The app says where it is reached, at each start and when that changes.
pub async fn register(call: &mut Call, token: &str) -> Answer {
    let caller = session::required(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let asked: Register = web::parse(&call.body(1024).await?)?;
    if !address(token) {
        return Err(Fail::saying(Code::BadRequest, "Not an address"));
    }
    // Under 18 there is nothing a message could be about.
    if !on(&call.env) || !caller.adult {
        return reply::done();
    }
    let wanted = asked.kinds.unwrap_or_else(|| Kind::ALL.to_vec());
    let kinds: Vec<&str> = Kind::ALL
        .into_iter()
        .filter(|k| wanted.contains(k))
        .map(Kind::name)
        .collect();
    let kinds = kinds.join(",");
    #[derive(Deserialize)]
    struct Kept {
        account_id: String,
        session: String,
        kinds: String,
        seen_day: i64,
    }
    let query = "SELECT account_id, session, kinds, seen_day FROM push_tokens WHERE token = ?1";
    let kept = store::one::<Kept>(sql!(&call.db, query, token)?).await?;
    let same = kept.as_ref().is_some_and(|k| {
        k.account_id == caller.id && k.session == caller.session() && k.kinds == kinds
    });
    // Once a day is often enough to say it is still used.
    if same && kept.is_some_and(|k| k.seen_day == call.day()) {
        return reply::done();
    }
    if !same {
        call.count_write(&caller.id).await?;
    }
    // The newest phone stays whatever else there is.
    let room = "DELETE FROM push_tokens WHERE account_id = ?1 AND token <> ?2 AND token NOT IN
        (SELECT token FROM push_tokens WHERE account_id = ?1 AND token <> ?2 ORDER BY seen_day DESC LIMIT ?3)";
    let put = "INSERT INTO push_tokens (token, account_id, session, kinds, seen_day)
        VALUES (?1, ?2, ?3, ?4, ?5) ON CONFLICT (token) DO UPDATE SET account_id = excluded.account_id,
        session = excluded.session, kinds = excluded.kinds, seen_day = excluded.seen_day";
    let batch = vec![
        sql!(&call.db, room, caller.id, token, PHONES - 1)?,
        sql!(
            &call.db,
            put,
            token,
            caller.id,
            caller.session(),
            kinds,
            call.day()
        )?,
    ];
    call.db.batch(batch).await?;
    reply::done()
}

/// This phone wants no more.
pub async fn forget(call: &mut Call, token: &str) -> Answer {
    let caller = session::required(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let query = "DELETE FROM push_tokens WHERE token = ?1 AND account_id = ?2";
    sql!(&call.db, query, token, caller.id)?.run().await?;
    reply::done()
}

/// Sends what a request left to tell. A failure is logged and nothing more: the app finds out
/// when it is next opened.
pub async fn deliver(env: Env, notes: Vec<Note>) {
    for note in notes {
        if let Err(fail) = send(&env, note).await {
            fail.log("message");
        }
    }
}

#[derive(Deserialize)]
struct Key {
    project_id: String,
    client_email: String,
    private_key: String,
}

async fn send(env: &Env, note: Note) -> Answer<()> {
    let key: Key = serde_json::from_str(&env.secret(SECRET)?.to_string())
        // Never the parser's words: they can quote the key.
        .map_err(|_| Fail::internal("the service account's key is not readable"))?;
    let db = env.d1("DB")?;
    let now = js_sys::Date::now() as i64;
    let wanted = format!(",{},", note.kind.name());
    let to = serde_json::to_string(&note.to).map_err(Fail::internal)?;

    // Counts the message against each one's day, and gives who is to get it.
    #[derive(Deserialize)]
    struct Id {
        id: String,
    }
    let query = include_str!("queries/push_count.sql");
    let day = now / 86_400_000;
    let people = store::all::<Id>(sql!(&db, query, to, day, wanted, note.by)?).await?;
    if people.is_empty() {
        return Ok(());
    }
    let people: Vec<String> = people.into_iter().map(|p| p.id).collect();
    let people = serde_json::to_string(&people).map_err(Fail::internal)?;
    #[derive(Deserialize)]
    struct Phone {
        token: String,
    }
    let query = include_str!("queries/push_to.sql");
    let phones = store::all::<Phone>(sql!(&db, query, people, wanted)?).await?;

    let access = access(&key, now).await?;
    let data = serde_json::json!({ "kind": note.kind });
    // That it has begun is of no use to hear tomorrow.
    let ttl = if note.kind == Kind::Started {
        "10800s"
    } else {
        "86400s"
    };
    let url = format!(
        "https://fcm.googleapis.com/v1/projects/{}/messages:send",
        key.project_id
    );
    // At most 7 others (PEOPLE) with 5 phones each and one token: under the free plan's 50 outside
    // requests for one of ours.
    for some in phones.chunks(AT_ONCE) {
        let sends = some.iter().map(|phone| {
            let message = serde_json::json!({ "message": {
                "fid": phone.token,
                "data": data,
                "android": { "priority": "HIGH", "ttl": ttl },
            }});
            one(&db, &url, &access, &phone.token, message.to_string())
        });
        for sent in join_all(sends).await {
            if let Err(fail) = sent {
                fail.log("message");
            }
        }
    }
    Ok(())
}

async fn one(db: &D1Database, url: &str, access: &str, token: &str, message: String) -> Answer<()> {
    let authorization = format!("Bearer {access}");
    let response = post(url, "application/json", Some(&authorization), message).await?;
    match response.status_code() {
        200 => Ok(()),
        // UNREGISTERED: Google says the address is gone.
        404 => {
            let query = "DELETE FROM push_tokens WHERE token = ?1";
            sql!(db, query, token)?.run().await?;
            Ok(())
        }
        status => {
            if status == 401 {
                ACCESS.with_borrow_mut(|kept| *kept = None);
            }
            Err(Fail::internal(format!("Google answered {status}")))
        }
    }
}

async fn post(
    url: &str,
    kind: &str,
    authorization: Option<&str>,
    body: String,
) -> Answer<Response> {
    let headers = Headers::new();
    headers.set("Content-Type", kind)?;
    if let Some(authorization) = authorization {
        headers.set("Authorization", authorization)?;
    }
    let mut init = RequestInit::new();
    init.with_method(Method::Post)
        .with_headers(headers)
        .with_body(Some(JsValue::from_str(&body)));
    let request = Request::new_with_init(url, &init)?;
    Ok(Fetch::Request(request).send().await?)
}

struct Access {
    email: String,
    token: String,
    until: i64,
}

thread_local! {
    /// Kept in the isolate's memory for its hour: no read of the database, and a new isolate asks
    /// Google once.
    static ACCESS: RefCell<Option<Access>> = const { RefCell::new(None) };
}

/// A token of Google's for sending, asked for with a JWT signed by the service account's key.
/// https://developers.google.com/identity/protocols/oauth2/service-account
async fn access(key: &Key, now: i64) -> Answer<String> {
    let kept = ACCESS.with_borrow(|kept| {
        let kept = kept.as_ref()?;
        (kept.email == key.client_email && now < kept.until).then(|| kept.token.clone())
    });
    if let Some(token) = kept {
        return Ok(token);
    }
    let header = serde_json::json!({ "alg": "RS256", "typ": "JWT" });
    let claims = serde_json::json!({
        "iss": key.client_email,
        "scope": SCOPE,
        "aud": TOKENS_URL,
        "iat": now / 1000,
        "exp": now / 1000 + 3600,
    });
    let signed = format!(
        "{}.{}",
        base64url(header.to_string().as_bytes()),
        base64url(claims.to_string().as_bytes())
    );
    let signature = sign(&key.private_key, &signed).await?;
    let body = format!(
        "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion={signed}.{}",
        base64url(&signature)
    );
    let mut response = post(TOKENS_URL, "application/x-www-form-urlencoded", None, body).await?;
    if response.status_code() != 200 {
        let status = response.status_code();
        return Err(Fail::internal(format!("Google gave no token: {status}")));
    }
    #[derive(Deserialize)]
    struct Given {
        access_token: String,
        expires_in: i64,
    }
    let given: Given = response.json().await?;
    ACCESS.with_borrow_mut(|kept| {
        *kept = Some(Access {
            email: key.client_email.clone(),
            token: given.access_token.clone(),
            // Some minutes early, so that it does not run out on the way.
            until: now + (given.expires_in - 300) * 1000,
        });
    });
    Ok(given.access_token)
}

/// RS256 with a PKCS#8 key in PEM, by the runtime's own cryptography.
async fn sign(pem: &str, data: &str) -> Answer<Vec<u8>> {
    let failed = |_| Fail::internal("the service account's key could not sign");
    let body: String = pem
        .lines()
        .filter(|line| !line.starts_with("-----"))
        .collect();
    let der = check::base64url(
        &body
            .trim_end_matches('=')
            .replace('+', "-")
            .replace('/', "_"),
    )
    .ok_or_else(|| Fail::internal("the service account's key is not readable"))?;
    let algorithm =
        js_sys::JSON::parse(r#"{"name":"RSASSA-PKCS1-v1_5","hash":"SHA-256"}"#).map_err(failed)?;
    let subtle = web::crypto()?.subtle();
    let raw = Uint8Array::from(der.as_slice());
    let promise = subtle
        .import_key_with_object(
            "pkcs8",
            raw.unchecked_ref(),
            algorithm.unchecked_ref(),
            false,
            &js_sys::Array::of1(&"sign".into()),
        )
        .map_err(failed)?;
    let key: CryptoKey = JsFuture::from(promise)
        .await
        .map_err(failed)?
        .unchecked_into();
    let promise = subtle
        .sign_with_str_and_u8_array("RSASSA-PKCS1-v1_5", &key, data.as_bytes())
        .map_err(failed)?;
    let signature = JsFuture::from(promise).await.map_err(failed)?;
    Ok(Uint8Array::new(&signature).to_vec())
}

fn base64url(bytes: &[u8]) -> String {
    const LETTERS: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    let mut text = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let n = chunk
            .iter()
            .enumerate()
            .fold(0u32, |n, (i, b)| n | u32::from(*b) << (16 - 8 * i));
        for i in 0..=chunk.len() {
            text.push(char::from(LETTERS[(n >> (18 - 6 * i) & 63) as usize]));
        }
    }
    text
}
