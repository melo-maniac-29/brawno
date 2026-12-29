//! Accounts and their sessions. A session is a random token; only its hash is stored.
use brawno_api::{Code, Session, SignIn};
use serde::Deserialize;

use crate::{
    check, google,
    reply::{self, Answer, Fail},
    store::{self, sql},
    web::{self, Call},
};

const LASTS_MS: i64 = 90 * 86_400_000;
const WRITES_KEPT_MS: i64 = 30 * 86_400_000;

/// Who a request is from, once their session is checked.
pub struct Caller {
    pub id: String,
    pub adult: bool,
    /// A person has listed a plan of theirs, so the next ones need no review.
    pub trusted: bool,
    session: String,
}

/// The signed-in account, or None without an `Authorization` header. A header that no longer works is
/// an error everywhere, so that the phone learns its session ended.
pub async fn caller(call: &Call) -> Answer<Option<Caller>> {
    let Some(header) = call.header("Authorization")? else {
        return Ok(None);
    };
    let signed_out = || Fail::new(Code::SignedOut);
    let token = header.strip_prefix("Bearer ").ok_or_else(signed_out)?;
    let hash = web::sha256(token.as_bytes()).await?;
    #[derive(Deserialize)]
    struct Row {
        id: String,
        adult_month: i64,
        trusted: i64,
    }
    let query = "SELECT a.id, a.adult_month, a.trusted FROM sessions s JOIN accounts a ON a.id = s.account_id
                 WHERE s.token_hash = ?1 AND s.expires_at > ?2";
    let row = store::one::<Row>(sql!(&call.db, query, hash, call.now)?).await?;
    let row = row.ok_or_else(signed_out)?;
    Ok(Some(Caller {
        id: row.id,
        adult: row.adult_month <= call.month(),
        trusted: row.trusted != 0,
        session: hash,
    }))
}

pub async fn required(call: &Call) -> Answer<Caller> {
    caller(call)
        .await?
        .ok_or_else(|| Fail::new(Code::SignedOut))
}

pub async fn sign_in(call: &mut Call) -> Answer {
    call.limit("LIMIT_SIGN_IN", &call.address()).await?;
    let asked: SignIn = web::parse(&call.body(8 * 1024).await?)?;
    let clients = call.env.var("GOOGLE_CLIENT_IDS")?.to_string();
    let subject = google::subject(&asked.id_token, &clients, call.now).await?;

    #[derive(Deserialize)]
    struct Row {
        id: String,
    }
    let find = || {
        sql!(
            &call.db,
            "SELECT id FROM accounts WHERE google_sub = ?1",
            subject
        )
    };
    let account = match store::one::<Row>(find()?).await? {
        Some(row) => row.id,
        None => {
            let born = asked.born.ok_or_else(|| Fail::new(Code::BirthDateNeeded))?;
            let adult_month = check::adult_month(born, call.month())?;
            let query = "INSERT INTO accounts (id, google_sub, adult_month, created_at, updated_at)
                         VALUES (?1, ?2, ?3, ?4, ?4) ON CONFLICT (google_sub) DO NOTHING";
            let id = web::hex(&web::random::<16>()?);
            sql!(&call.db, query, id, subject, adult_month, call.now)?
                .run()
                .await?;
            let row = store::one::<Row>(find()?).await?;
            row.ok_or_else(|| Fail::internal("a new account is not there"))?
                .id
        }
    };

    let token = web::hex(&web::random::<32>()?);
    let expires_at = call.now + LASTS_MS;
    let insert = "INSERT INTO sessions (token_hash, account_id, expires_at) VALUES (?1, ?2, ?3)";
    let hash = web::sha256(token.as_bytes()).await?;
    // What has run out goes when its account comes back.
    let ended = "DELETE FROM sessions WHERE account_id = ?1 AND expires_at <= ?2";
    let old = "DELETE FROM writes WHERE account_id = ?1 AND at < ?2";
    call.db
        .batch(vec![
            sql!(&call.db, insert, hash, account, expires_at)?,
            sql!(&call.db, ended, account, call.now)?,
            sql!(&call.db, old, account, call.now - WRITES_KEPT_MS)?,
        ])
        .await?;
    reply::json(&Session {
        token,
        expires_at,
        account_id: account,
    })
}

pub async fn sign_out(call: &mut Call) -> Answer {
    let caller = required(call).await?;
    let query = "DELETE FROM sessions WHERE token_hash = ?1";
    sql!(&call.db, query, caller.session)?.run().await?;
    reply::done()
}

pub async fn sign_out_everywhere(call: &mut Call) -> Answer {
    let caller = required(call).await?;
    let query = "DELETE FROM sessions WHERE account_id = ?1";
    sql!(&call.db, query, caller.id)?.run().await?;
    reply::done()
}
