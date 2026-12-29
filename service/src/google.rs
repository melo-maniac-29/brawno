//! Checks an ID token from Google sign-in: signed by one of Google's published keys, made for our app,
//! and not expired. Nothing in it is believed before that.
use std::cell::RefCell;

use brawno_api::Code;
use serde::{Deserialize, Serialize};
use web_sys::{js_sys, wasm_bindgen::JsCast, CryptoKey};
use worker::{wasm_bindgen_futures::JsFuture, Fetch, Url};

use crate::{
    check,
    reply::{Answer, Fail},
    web::crypto,
};

const KEYS: &str = "https://www.googleapis.com/oauth2/v3/certs";
/// A key id we do not have makes us ask again, but not more often than this.
const ASK_AGAIN_MS: i64 = 60_000;

#[derive(Clone, Serialize, Deserialize)]
struct Jwk {
    kid: String,
    kty: String,
    alg: String,
    n: String,
    e: String,
}

struct Kept {
    keys: Vec<Jwk>,
    fetched: i64,
    until: i64,
}

thread_local! {
    static KEPT: RefCell<Option<Kept>> = const { RefCell::new(None) };
}

async fn key(kid: &str, now: i64) -> Answer<Option<Jwk>> {
    let kept = KEPT.with_borrow(|kept| {
        let kept = kept.as_ref().filter(|k| now < k.until)?;
        let found = kept.keys.iter().find(|k| k.kid == kid).cloned();
        (found.is_some() || now < kept.fetched + ASK_AGAIN_MS).then_some(found)
    });
    if let Some(found) = kept {
        return Ok(found);
    }
    #[derive(Deserialize)]
    struct Set {
        keys: Vec<Jwk>,
    }
    let url = Url::parse(KEYS).map_err(Fail::internal)?;
    let mut response = Fetch::Url(url).send().await?;
    if response.status_code() != 200 {
        return Err(Fail::internal("Google's keys could not be fetched"));
    }
    let cached = response.headers().get("Cache-Control")?.unwrap_or_default();
    let keys = response.json::<Set>().await?.keys;
    let found = keys.iter().find(|k| k.kid == kid).cloned();
    KEPT.with_borrow_mut(|kept| {
        *kept = Some(Kept {
            keys,
            fetched: now,
            until: now + check::max_age(&cached) * 1000,
        });
    });
    Ok(found)
}

/// What a token we can believe says.
pub struct Token {
    /// The Google account id.
    pub subject: String,
    pub nonce: String,
}

/// Checks the token. `clients` are our sign-in client ids, comma-separated.
pub async fn verify(token: &str, clients: &str, now: i64) -> Answer<Token> {
    let refused = || Fail::new(Code::BadToken);
    let jwt = check::jwt(token).ok_or_else(refused)?;
    let subject = check::claims(&jwt.claims, clients, now / 1000).ok_or_else(refused)?;
    let jwk = key(&jwt.kid, now).await?.ok_or_else(refused)?;

    let failed = |_| Fail::internal("Google's key could not be used");
    let jwk = serde_json::to_string(&jwk).map_err(Fail::internal)?;
    let jwk = js_sys::JSON::parse(&jwk).map_err(failed)?;
    let algorithm =
        js_sys::JSON::parse(r#"{"name":"RSASSA-PKCS1-v1_5","hash":"SHA-256"}"#).map_err(failed)?;
    let usages = js_sys::Array::of1(&"verify".into());
    let subtle = crypto()?.subtle();
    let promise = subtle
        .import_key_with_object(
            "jwk",
            jwk.unchecked_ref(),
            algorithm.unchecked_ref(),
            false,
            &usages,
        )
        .map_err(failed)?;
    let key: CryptoKey = JsFuture::from(promise)
        .await
        .map_err(failed)?
        .unchecked_into();
    let promise = subtle
        .verify_with_object_and_u8_array_and_u8_array(
            algorithm.unchecked_ref(),
            &key,
            &jwt.signature,
            jwt.signed.as_bytes(),
        )
        .map_err(|_| refused())?;
    let good = JsFuture::from(promise).await.map_err(|_| refused())?;
    if good.as_bool() == Some(true) {
        Ok(Token {
            subject,
            nonce: jwt.claims.nonce,
        })
    } else {
        Err(refused())
    }
}
