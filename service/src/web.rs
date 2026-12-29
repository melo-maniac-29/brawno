//! One request: its body, who sent it, limits, and the few things the runtime provides.
use brawno_api::{Code, WRITE_ID};
use futures_util::StreamExt;
use web_sys::{
    js_sys::{self, Date, Reflect, Uint8Array},
    wasm_bindgen::{JsCast, JsValue},
    Crypto,
};
use worker::{wasm_bindgen_futures::JsFuture, D1Database, Env, Method, Request};

use crate::{
    check,
    reply::{Answer, Fail},
    session::Caller,
    store::{self, sql, Write},
};

const WRITES_A_DAY: i64 = 200;

pub struct Call {
    pub req: Request,
    pub env: Env,
    pub db: D1Database,
    /// Milliseconds since 1970.
    pub now: i64,
}

impl Call {
    pub fn new(req: Request, env: Env) -> Answer<Self> {
        let db = env.d1("DB")?;
        let now = Date::now() as i64;
        Ok(Call { req, env, db, now })
    }

    /// Months since year 0, as the age rules count them.
    pub fn month(&self) -> i64 {
        let date = Date::new(&JsValue::from_f64(self.now as f64));
        i64::from(date.get_utc_full_year()) * 12 + i64::from(date.get_utc_month())
    }

    /// Days since 1970, as the daily limit counts them.
    pub fn day(&self) -> i64 {
        self.now / 86_400_000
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
    /// use up what the database may write. Deleting the account is never refused.
    pub async fn count_write(&self, account: &str) -> Answer<()> {
        let query = "UPDATE accounts SET writes_today = CASE WHEN write_day = ?2 THEN writes_today + 1 ELSE 1 END,
                     write_day = ?2 WHERE id = ?1 AND (write_day <> ?2 OR writes_today < ?3) RETURNING writes_today AS n";
        if store::number(sql!(&self.db, query, account, self.day(), WRITES_A_DAY)?).await? == 0 {
            return Err(Fail::new(Code::RateLimited));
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

    /// Starts a write: limits the account and reads the phone's id for it.
    pub async fn write(&self, caller: &Caller, body: &[u8]) -> Answer<Write> {
        self.limit("LIMIT_ACCOUNT", &caller.id).await?;
        // Leaving is always possible.
        if (self.req.method(), self.req.path().as_str()) != (Method::Delete, "/v1/me") {
            self.count_write(&caller.id).await?;
        }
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
        Ok(Write {
            account: caller.id.clone(),
            id,
            request,
        })
    }

    /// Whether this very write was done before.
    pub async fn seen(&self, write: &Write) -> Answer<bool> {
        store::seen(&self.db, write).await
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
