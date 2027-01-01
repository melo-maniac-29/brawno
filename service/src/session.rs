//! Accounts and their sessions. A session is a random token; only its hash is stored.
use brawno_api::{Born, Code, Nonce, Opened, Session, SignIn};
use serde::Deserialize;
use worker::D1Database;

use crate::{
    check, google,
    reply::{self, Answer, Fail},
    store::{self, sql},
    team,
    web::{self, Call},
};

const LASTS_MS: i64 = 90 * 86_400_000;

/// Who a request is from, once their session is checked.
#[derive(Clone)]
pub struct Caller {
    pub id: String,
    pub adult: bool,
    /// A person has listed a plan of theirs, so the next ones need no review.
    pub trusted: bool,
    session: String,
}

impl Caller {
    /// What the database knows this sign-in by.
    pub fn session(&self) -> &str {
        &self.session
    }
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

const PROVIDER: &str = "google";
const NONCE_LASTS_S: i64 = 600;
const TOO_YOUNG_BARRED_MS: i64 = 30 * 86_400_000;
/// A session in use is made to last again once this little of it is left.
const RENEW_UNDER_MS: i64 = 60 * 86_400_000;

/// Costs no database write: the service knows its own nonces by their mac.
pub async fn nonce(call: &mut Call) -> Answer {
    // Higher than for signing in: many phones may share an address.
    call.limit("LIMIT_NONCE", &call.address()).await?;
    let random = web::hex(&web::random::<16>()?);
    let signed = format!("{}.{random}", call.now / 1000 + NONCE_LASTS_S);
    let mac = web::keyed_hash(&call.env, "nonce", &signed).await?;
    reply::json(&Nonce {
        nonce: format!("{signed}.{mac}"),
    })
}

#[derive(Deserialize)]
struct SignedUp {
    account_id: String,
}

pub async fn sign_in(call: &mut Call) -> Answer {
    call.limit("LIMIT_SIGN_IN", &call.address()).await?;
    let asked: SignIn = web::parse(&call.body(8 * 1024).await?)?;
    let clients = call.env.var("GOOGLE_CLIENT_IDS")?.to_string();
    let token = google::verify(&asked.id_token, &clients, call.now).await?;

    let refused = || Fail::new(Code::BadToken);
    let (signed, mac, expires) = check::nonce(&token.nonce, call.now / 1000).ok_or_else(refused)?;
    if !check::same(&web::keyed_hash(&call.env, "nonce", signed).await?, mac) {
        return Err(refused());
    }
    let nonce = web::sha256(token.nonce.as_bytes()).await?;
    let query = "SELECT count(*) AS n FROM used_nonces WHERE hash = ?1";
    if store::number(sql!(&call.db, query, nonce)?).await? != 0 {
        return Err(refused());
    }

    let find = "SELECT account_id FROM sign_ins WHERE provider = ?1 AND subject = ?2";
    let find = || sql!(&call.db, find, PROVIDER, token.subject);
    let key = web::keyed_hash(
        &call.env,
        "sign-in",
        &format!("{PROVIDER}:{}", token.subject),
    )
    .await?;
    let account = match store::one::<SignedUp>(find()?).await? {
        Some(row) => row.account_id,
        None => {
            create(call, &token.subject, &key, asked.born).await?;
            let row = store::one::<SignedUp>(find()?).await?;
            row.ok_or_else(|| Fail::internal("a new account is not there"))?
                .account_id
        }
    };

    call.count_sign_in(&account).await?;
    let session = web::hex(&web::random::<32>()?);
    let expires_at = call.now + LASTS_MS;
    let hash = web::sha256(session.as_bytes()).await?;
    let used = "INSERT INTO used_nonces (hash, expires_at) VALUES (?1, ?2)";
    let insert = "INSERT INTO sessions (token_hash, account_id, expires_at) VALUES (?1, ?2, ?3)";
    // Under the secret of today, so that a bar written later is found.
    let rekey = "UPDATE sign_ins SET key = ?3 WHERE provider = ?1 AND subject = ?2 AND key <> ?3";
    let came = "UPDATE accounts SET seen_week = ?2 WHERE id = ?1 AND seen_week IS NOT ?2";
    let batch = vec![
        // Fails for a nonce already used, and with it the session.
        sql!(&call.db, used, nonce, expires * 1000)?,
        sql!(&call.db, insert, hash, account, expires_at)?,
        sql!(&call.db, rekey, PROVIDER, token.subject, key)?,
        sql!(&call.db, came, account, call.week())?,
    ];
    call.db.batch(batch).await.map_err(|e| {
        let fail = Fail::from(e);
        if fail.is_taken("used_nonces") {
            refused()
        } else {
            fail
        }
    })?;
    reply::json(&Session {
        token: session,
        expires_at,
        account_id: account,
    })
}

/// A new account, unless this sign-in is barred or too young.
async fn create(call: &Call, subject: &str, key: &str, born: Option<Born>) -> Answer<()> {
    #[derive(Deserialize)]
    struct Bar {
        reason: String,
        adult_month: Option<i64>,
    }
    let query =
        "SELECT reason, adult_month FROM barred WHERE key = ?1 AND (until IS NULL OR until > ?2)";
    let bar = store::one::<Bar>(sql!(&call.db, query, key, call.now)?).await?;
    let adult_month = match bar {
        // A deleted account under 18 gets its age back, whatever is said now.
        Some(Bar {
            adult_month: Some(month),
            ..
        }) => month,
        // The stored name is from when the age was 13.
        Some(bar) if bar.reason == "under_13" => return Err(Fail::new(Code::TooYoung)),
        Some(_) => return Err(Fail::new(Code::Barred)),
        None => {
            let born = born.ok_or_else(|| Fail::new(Code::BirthDateNeeded))?;
            match check::adult_month(born, call.month()) {
                Err(fail) if fail.code == Code::TooYoung => {
                    let bar = "INSERT INTO barred (key, reason, until) VALUES (?1, 'under_13', ?2)
                               ON CONFLICT (key) DO UPDATE SET reason = excluded.reason, until = excluded.until,
                               adult_month = NULL WHERE barred.until IS NOT NULL";
                    let until = call.now + TOO_YOUNG_BARRED_MS;
                    sql!(&call.db, bar, key, until)?.run().await?;
                    return Err(fail);
                }
                checked => checked?,
            }
        }
    };
    let id = web::hex(&web::random::<16>()?);
    let account = "INSERT INTO accounts
                   (id, adult_month, created_at, updated_at, write_day, writes_today, signin_day, signins_today,
                    team_day, teams_today, join_day, joins_today, seen_week)
                   SELECT ?1, ?2, ?3, ?3, ?4, coalesce(s.writes, 0), ?4, coalesce(s.sign_ins, 0),
                     ?4, coalesce(s.teams, 0), ?4, coalesce(s.joins, 0), ?6
                   FROM (SELECT 1) LEFT JOIN spent_writes s ON s.key = ?5 AND s.day = ?4";
    let sign_in =
        "INSERT INTO sign_ins (provider, subject, account_id, key) VALUES (?1, ?2, ?3, ?4)";
    let batch = vec![
        sql!(
            &call.db,
            account,
            id,
            adult_month,
            call.now,
            call.day(),
            key,
            call.week()
        )?,
        sql!(&call.db, sign_in, PROVIDER, subject, id, key)?,
    ];
    match call.db.batch(batch).await {
        Ok(_) => Ok(()),
        // The same first sign-in twice at once: the other one made the account.
        Err(e) => {
            let fail = Fail::from(e);
            if fail.is_taken("sign_ins") {
                Ok(())
            } else {
                Err(fail)
            }
        }
    }
}

/// "I opened the app", once a week from each phone: all that is counted of using it. Nothing is
/// written when this week is known already, and a session in use does not run out.
pub async fn opened(call: &mut Call) -> Answer {
    let caller = required(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    let came = "UPDATE accounts SET seen_week = ?2 WHERE id = ?1 AND seen_week IS NOT ?2";
    let renew = "UPDATE sessions SET expires_at = ?2 WHERE token_hash = ?1 AND expires_at < ?3";
    let until = call.now + LASTS_MS;
    let batch = vec![
        sql!(&call.db, came, caller.id, call.week())?,
        sql!(
            &call.db,
            renew,
            caller.session,
            until,
            call.now + RENEW_UNDER_MS
        )?,
    ];
    call.db.batch(batch).await?;
    reply::private(&Opened {
        adult: caller.adult,
    })
}

/// Removes what has run out. Run daily. Each removal is apart, so that one failing leaves the others.
pub async fn clean(db: &D1Database, now: i64) {
    macro_rules! queries {
        ($($name:literal),*) => {
            [$(($name, include_str!(concat!("queries/", $name, ".sql")))),*]
        };
    }
    for (name, query) in queries![
        "expired_sessions",
        "expired_writes",
        "expired_bars",
        "expired_nonces",
        "expired_handles",
        "expired_spent_writes",
        "expired_shown",
        "expired_meet_plans",
        "expired_meets",
        "expired_push"
    ] {
        if let Err(fail) = run(db, query, now).await {
            fail.log(&format!("daily job: {name}"));
        }
    }
}

async fn run(db: &D1Database, query: &str, now: i64) -> Answer<()> {
    sql!(db, query, now)?.run().await?;
    Ok(())
}

pub async fn sign_out(call: &mut Call) -> Answer {
    let caller = required(call).await?;
    let query = "DELETE FROM sessions WHERE token_hash = ?1";
    sql!(&call.db, query, caller.session)?.run().await?;
    reply::done()
}

pub async fn sign_out_everywhere(call: &mut Call) -> Answer {
    let caller = required(call).await?;
    team::quit(call, &caller.id, false).await?;
    let query = "DELETE FROM sessions WHERE account_id = ?1";
    sql!(&call.db, query, caller.id)?.run().await?;
    reply::done()
}
