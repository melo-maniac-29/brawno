//! One request: its body, who sent it, limits, and the few things the runtime provides.
use brawno_api::{Code, WRITE_ID};
use futures_util::StreamExt;
use web_sys::{
    js_sys::{self, Date, Reflect, Uint8Array},
    wasm_bindgen::{JsCast, JsValue},
    Crypto,
};
use worker::{wasm_bindgen_futures::JsFuture, D1Database, Env, Request};

use crate::{
    check,
    push::Note,
    reply::{Answer, Fail},
    session::Caller,
    store::{self, sql, Write},
};

const WRITES_A_DAY: i64 = 200;
const SIGN_INS_A_DAY: i64 = 20;
const DAY_MS: i64 = 86_400_000;

pub struct Call {
    pub req: Request,
    pub env: Env,
    pub db: D1Database,
    /// Milliseconds since 1970.
    pub now: i64,
    /// Messages to send once it is answered ([`crate::push`]).
    pub notes: Vec<Note>,
}

impl Call {
    pub fn new(req: Request, env: Env) -> Answer<Self> {
        let db = env.d1("DB")?;
        let now = Date::now() as i64;
        let notes = Vec::new();
        Ok(Call {
            req,
            env,
            db,
            now,
            notes,
        })
    }

    /// Months since year 0, as the age rules count them.
    pub fn month(&self) -> i64 {
        let date = Date::new(&JsValue::from_f64(self.now as f64));
        i64::from(date.get_utc_full_year()) * 12 + i64::from(date.get_utc_month())
    }

    /// This week's Monday in days since 1970, as the weekly numbers count them.
    pub fn week(&self) -> i64 {
        // 1970 began on a Thursday.
        self.day() - (self.day() + 3) % 7
    }

    /// Days since 1970, as the daily limit counts them.
    pub fn day(&self) -> i64 {
        self.now / DAY_MS
    }

    /// A number that orders by time and does not count anything.
    pub fn order_number(&self) -> Answer<i64> {
        let [a, b] = random::<2>()?;
        Ok(self.now * 1000 + i64::from(u16::from_le_bytes([a, b]) % 1000))
    }

    pub fn header(&self, name: &str) -> Answer<Option<String>> {
        Ok(self.req.headers().get(name)?)
    }

    /// Who the request is from, for limits only. Cloudflare sets the header.
    pub fn address(&self) -> String {
        let address = self.header("CF-Connecting-IP").ok().flatten();
        check::network(&address.unwrap_or_default())
    }

    /// Counts a write of the account and refuses one more than a day allows, so that no account can
    /// use up what the database may write. Deleting the account does not count.
    pub async fn count_write(&self, account: &str) -> Answer<()> {
        self.count(account, "write_day", "writes_today", WRITES_A_DAY)
            .await
    }

    /// The same for signing in, apart, so that a day's writes never keep anyone out.
    pub async fn count_sign_in(&self, account: &str) -> Answer<()> {
        self.count(account, "signin_day", "signins_today", SIGN_INS_A_DAY)
            .await
    }

    pub async fn count(&self, account: &str, day: &str, count: &str, most: i64) -> Answer<()> {
        let query = format!(
            "UPDATE accounts SET {count} = CASE WHEN {day} = ?2 THEN {count} + 1 ELSE 1 END,
             {day} = ?2 WHERE id = ?1 AND ({day} <> ?2 OR {count} < ?3) RETURNING {count} AS n"
        );
        if store::number(sql!(&self.db, &query, account, self.day(), most)?).await? == 0 {
            return Err(Fail::daily_limit((self.day() + 1) * DAY_MS));
        }
        Ok(())
    }

    pub async fn limit(&self, limiter: &str, key: &str) -> Answer<()> {
        let outcome = self
            .env
            .rate_limiter(limiter)?
            .limit(key.to_string())
            .await?;
        if outcome.success {
            Ok(())
        } else {
            Err(Fail::new(Code::RateLimited))
        }
    }

    pub fn query(&self, name: &str) -> Answer<Option<String>> {
        let url = self.req.url()?;
        let value = url.query_pairs().find(|(n, _)| n == name);
        Ok(value.map(|(_, v)| v.into_owned()))
    }

    /// The body, read no further than `most` bytes.
    pub async fn body(&mut self, most: usize) -> Answer<Vec<u8>> {
        let said = self
            .header("Content-Length")?
            .and_then(|n| n.parse::<u64>().ok());
        if said.is_some_and(|n| n > most as u64) {
            return Err(Fail::new(Code::TooLarge));
        }
        let mut body = Vec::new();
        if self.req.inner().body().is_none() {
            return Ok(body);
        }
        let mut pieces = self.req.stream()?;
        while let Some(piece) = pieces.next().await {
            let piece = piece?;
            if body.len() + piece.len() > most {
                return Err(Fail::new(Code::TooLarge));
            }
            body.extend_from_slice(&piece);
        }
        Ok(body)
    }

    /// Starts a write: limits the account, reads the phone's id for it, and counts it unless it was
    /// done before. A `DELETE` is never counted, so that the day's writes keep nobody from leaving or
    /// removing: such a write is to be noted only if it removed something.
    pub async fn write(&self, caller: &Caller, body: &[u8]) -> Answer<Write> {
        let write = self.started(caller, body).await?;
        if !write.done && self.req.method() != worker::Method::Delete {
            self.count_write(&caller.id).await?;
        }
        Ok(write)
    }

    /// The same for a write that only takes away, such as ending or blocking: it counts while there
    /// is room in the day, and the day's limit never stops it. So the caller writes nothing when
    /// there is nothing to take away.
    pub async fn write_to_end(&self, caller: &Caller, body: &[u8]) -> Answer<Write> {
        let mut write = self.started(caller, body).await?;
        if !write.done {
            match self.count_write(&caller.id).await {
                Err(fail) if fail.code == Code::DailyLimit => write.over = true,
                other => other?,
            }
        }
        Ok(write)
    }

    async fn started(&self, caller: &Caller, body: &[u8]) -> Answer<Write> {
        self.limit("LIMIT_ACCOUNT", &caller.id).await?;
        let id = self.header(WRITE_ID)?.filter(|id| check::write_id(id));
        let id = id.ok_or_else(|| Fail::new(Code::WriteIdNeeded))?;
        // Only a hash is kept: a path can name another account, which may be deleted later.
        let asked = format!(
            "{} {} {}",
            self.req.method().as_ref(),
            self.req.path(),
            sha256(body).await?
        );
        let request = sha256(asked.as_bytes()).await?;
        let mut write = Write {
            account: caller.id.clone(),
            id,
            request,
            done: false,
            over: false,
        };
        write.done = store::seen(&self.db, &write).await?;
        Ok(write)
    }
}

/// Parses JSON the phone sent.
pub fn parse<T: serde::de::DeserializeOwned>(body: &[u8]) -> Answer<T> {
    serde_json::from_slice(body).map_err(|_| Fail::new(Code::BadRequest))
}

/// The runtime's own cryptography: it costs far less processor time than code of ours would.
pub fn crypto() -> Answer<Crypto> {
    let found = Reflect::get(&web_sys::js_sys::global(), &JsValue::from_str("crypto"));
    found
        .map(JsCast::unchecked_into)
        .map_err(|_| Fail::internal("no crypto"))
}

pub fn random<const N: usize>() -> Answer<[u8; N]> {
    let mut bytes = [0u8; N];
    crypto()?
        .get_random_values_with_u8_array(&mut bytes)
        .map_err(|_| Fail::internal("no random numbers"))?;
    Ok(bytes)
}

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// HMAC-SHA-256 with the service's own secret. `purpose` keeps one use from standing in for another.
pub async fn keyed_hash(env: &Env, purpose: &str, data: &str) -> Answer<String> {
    let secret = env.secret("SERVICE_KEY")?.to_string();
    if secret.len() < 32 {
        return Err(Fail::internal("SERVICE_KEY is too short"));
    }
    let failed = |_| Fail::internal("hmac failed");
    let algorithm = js_sys::JSON::parse(r#"{"name":"HMAC","hash":"SHA-256"}"#).map_err(failed)?;
    let subtle = crypto()?.subtle();
    let raw = Uint8Array::from(secret.as_bytes());
    let promise = subtle
        .import_key_with_object(
            "raw",
            raw.unchecked_ref(),
            algorithm.unchecked_ref(),
            false,
            &js_sys::Array::of1(&"sign".into()),
        )
        .map_err(failed)?;
    let key = JsFuture::from(promise).await.map_err(failed)?;
    let data = format!("{purpose}:{data}");
    let promise = subtle
        .sign_with_str_and_u8_array("HMAC", key.unchecked_ref(), data.as_bytes())
        .map_err(failed)?;
    let mac = JsFuture::from(promise).await.map_err(failed)?;
    Ok(hex(&Uint8Array::new(&mac).to_vec()))
}

pub async fn sha256(data: &[u8]) -> Answer<String> {
    let failed = |_| Fail::internal("sha256 failed");
    let promise = crypto()?
        .subtle()
        .digest_with_str_and_u8_array("SHA-256", data)
        .map_err(failed)?;
    let digest = JsFuture::from(promise).await.map_err(failed)?;
    Ok(hex(&Uint8Array::new(&digest).to_vec()))
}
