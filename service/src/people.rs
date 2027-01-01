//! Your account, profiles, following and blocking.
use brawno_api::{Code, Counts, Follow, FriendCode, Me, Person, Profile, ProfileEdit};
use serde::Deserialize;

use crate::{
    check, coach,
    may::{may, About, Action, Who},
    meet,
    reply::{self, Answer, Fail},
    session::{self, Caller},
    shown,
    store::{self, sql, Write},
    team,
    web::{self, Call},
};

#[derive(Deserialize)]
struct Account {
    id: String,
    adult_month: i64,
    tier: String,
    handle: Option<String>,
    name: String,
    line: String,
    town: String,
    links: String,
    avatar: String,
    version: i64,
}

impl Account {
    /// 18 or older and has saved a profile. A profile is never made public without being asked.
    fn public(&self, month: i64) -> bool {
        self.adult_month <= month && !self.name.is_empty()
    }

    fn profile(self) -> Answer<Profile> {
        Ok(Profile {
            links: serde_json::from_str(&self.links).map_err(Fail::internal)?,
            id: self.id,
            handle: self.handle,
            name: self.name,
            line: self.line,
            town: self.town,
            follows: false,
            follows_me: false,
            avatar: self.avatar,
            year: None,
            lift: None,
            week: None,
        })
    }
}

const ACCOUNT: &str =
    "SELECT id, adult_month, tier, handle, name, line, town, links, avatar, version FROM accounts";

async fn account(call: &Call, column: &str, value: &str) -> Answer<Option<Account>> {
    let query = format!("{ACCOUNT} WHERE {column} = ?1");
    store::one(sql!(&call.db, &query, value)?).await
}

pub fn who(caller: &Option<Caller>) -> Option<Who<'_>> {
    caller.as_ref().map(|c| Who {
        id: &c.id,
        adult: c.adult,
    })
}

/// Whether a block stands in the way of this action. A report still arrives from the one who made the
/// block: it is often sent along with it. The one who was blocked hears the same as ever.
pub async fn stands(
    call: &Call,
    caller: &Option<Caller>,
    action: Action,
    other: &str,
) -> Answer<bool> {
    match (caller, action) {
        (Some(caller), Action::Report) => {
            let query =
                "SELECT EXISTS (SELECT 1 FROM blocks WHERE account_id = ?1 AND other_id = ?2) AS n";
            Ok(store::number(sql!(&call.db, query, other, caller.id)?).await? != 0)
        }
        _ => between(call, caller, other).await,
    }
}

/// Whether either of the two has blocked the other. Nobody signed out is blocked.
pub async fn between(call: &Call, caller: &Option<Caller>, other: &str) -> Answer<bool> {
    let Some(caller) = caller else {
        return Ok(false);
    };
    let query = "SELECT EXISTS (SELECT 1 FROM blocks WHERE account_id = ?1 AND other_id = ?2)
                 OR EXISTS (SELECT 1 FROM blocks WHERE account_id = ?2 AND other_id = ?1) AS n";
    Ok(store::number(sql!(&call.db, query, caller.id, other)?).await? != 0)
}

/// An account as seen by itself, or as an id that nothing is known about.
fn itself(id: &str) -> About<'_> {
    About::Person {
        id,
        public: false,
        blocked: false,
    }
}

/// The signed-in account, to manage what is its own.
pub async fn own(call: &Call) -> Answer<Caller> {
    let caller = session::required(call).await?;
    let me = Who {
        id: &caller.id,
        adult: caller.adult,
    };
    may(Some(&me), Action::Manage, itself(&caller.id))?;
    Ok(caller)
}

async fn answer_me(call: &Call, id: &str) -> Answer {
    let found = account(call, "id", id).await?;
    let found = found.ok_or_else(|| Fail::new(Code::SignedOut))?;
    reply::private(&Me {
        adult: found.adult_month <= call.month(),
        tier: found.tier.clone(),
        version: found.version,
        profile: found.profile()?,
    })
}

pub async fn me(call: &mut Call) -> Answer {
    let caller = own(call).await?;
    answer_me(call, &caller.id).await
}

pub async fn edit_profile(call: &mut Call) -> Answer {
    let caller = own(call).await?;
    let me = Who {
        id: &caller.id,
        adult: caller.adult,
    };
    may(Some(&me), Action::EditProfile, itself(&caller.id))?;
    let body = call.body(8 * 1024).await?;
    let write = call.write(&caller, &body).await?;
    if !write.done {
        let edit = check::profile(web::parse::<ProfileEdit>(&body)?)?;
        let links = serde_json::to_string(&edit.links).map_err(Fail::internal)?;
        let query = "UPDATE accounts SET handle = ?2, name = ?3, line = ?4, town = ?5, links = ?6,
                     avatar = coalesce(?8, avatar), version = version + 1, updated_at = ?7
                     WHERE id = ?1 AND (handle IS NOT ?2 OR name <> ?3 OR line <> ?4 OR town <> ?5 OR links <> ?6
                     OR avatar <> coalesce(?8, avatar))";
        let update = sql!(
            &call.db,
            query,
            caller.id,
            edit.handle,
            edit.name,
            edit.line,
            edit.town,
            links,
            call.now,
            edit.avatar
        )?;
        store::once(&call.db, &write, call.now, vec![update])
            .await
            .map_err(|e| {
                if e.is_taken("accounts.handle") {
                    Fail::new(Code::HandleTaken)
                } else {
                    e
                }
            })?;
    }
    answer_me(call, &caller.id).await
}

/// Everything of the account goes with it: the tables delete their rows when it does.
pub async fn delete_me(call: &mut Call) -> Answer {
    let caller = own(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    team::quit(call, &caller.id, true).await?;
    // Under 18, deleting and starting again must not give another age.
    let bar = "INSERT INTO barred (key, reason, until, adult_month)
               SELECT s.key, 'deleted_minor',
                 unixepoch(printf('%04d-%02d-01', a.adult_month / 12, a.adult_month % 12 + 1)) * 1000, a.adult_month
               FROM sign_ins s JOIN accounts a ON a.id = s.account_id
               WHERE s.account_id = ?1 AND a.adult_month > ?2
               ON CONFLICT (key) DO UPDATE SET reason = excluded.reason, until = excluded.until,
               adult_month = excluded.adult_month WHERE barred.until IS NOT NULL";
    // Nor a new day of writes, sign-ins and team workouts.
    let spent = "INSERT INTO spent_writes (key, day, writes, sign_ins, teams, joins)
                 SELECT s.key, ?2, CASE WHEN a.write_day = ?2 THEN a.writes_today ELSE 0 END,
                   CASE WHEN a.signin_day = ?2 THEN a.signins_today ELSE 0 END,
                   CASE WHEN a.team_day = ?2 THEN a.teams_today ELSE 0 END,
                   CASE WHEN a.join_day = ?2 THEN a.joins_today ELSE 0 END
                 FROM sign_ins s JOIN accounts a ON a.id = s.account_id
                 WHERE s.account_id = ?1 AND ?2 IN (a.write_day, a.signin_day, a.team_day, a.join_day)
                 ON CONFLICT (key) DO UPDATE SET day = excluded.day, writes = excluded.writes,
                 sign_ins = excluded.sign_ins, teams = excluded.teams, joins = excluded.joins";
    let delete = "DELETE FROM accounts WHERE id = ?1";
    let batch = vec![
        sql!(&call.db, bar, caller.id, call.month())?,
        sql!(&call.db, spent, caller.id, call.day())?,
        sql!(&call.db, delete, caller.id)?,
    ];
    call.db.batch(batch).await?;
    // The stores of everyone who was coached by or through this account.
    coach::reconcile(&call.env, &call.db).await;
    reply::done()
}

/// A profile and what it shows the one asking, in one look at the database.
#[derive(Deserialize)]
struct Found {
    id: String,
    adult_month: i64,
    handle: Option<String>,
    name: String,
    line: String,
    town: String,
    links: String,
    avatar: String,
    blocked: i64,
    /// None when not followed; 0 for a follow made under 18.
    i_follow: Option<i64>,
    follows_me: i64,
    year_for: Option<i64>,
    year_to: Option<String>,
    year: Option<String>,
    lift_for: Option<i64>,
    lift: Option<String>,
    week_for: Option<i64>,
    week_of: Option<String>,
    week: Option<String>,
}

pub async fn profile(call: &mut Call, handle: &str) -> Answer {
    let caller = session::caller(call).await?;
    let viewer = caller.as_ref().map_or("", |c| &c.id);
    let query = include_str!("queries/profile.sql");
    let statement = sql!(&call.db, query, handle, viewer, call.now / 1000)?;
    let found = store::one::<Found>(statement).await?;
    let found = found.ok_or_else(|| Fail::new(Code::NotFound))?;
    let about = About::Person {
        id: &found.id,
        public: found.adult_month <= call.month() && !found.name.is_empty(),
        blocked: found.blocked != 0,
    };
    may(who(&caller).as_ref(), Action::See, about)?;
    let friend = found.i_follow == Some(1) && found.follows_me != 0;
    let sees = |stored| {
        let about = About::Part {
            owner: &found.id,
            audience: shown::audience(stored),
            friend,
        };
        may(who(&caller).as_ref(), Action::SeeFacts, about).is_ok()
    };
    let (year, lift, week) = (
        sees(found.year_for),
        sees(found.lift_for),
        sees(found.week_for),
    );
    reply::private(&Profile {
        links: serde_json::from_str(&found.links).map_err(Fail::internal)?,
        year: shown::year(found.year, found.year_to).filter(|_| year),
        lift: shown::lift(found.lift).filter(|_| lift),
        week: shown::week(found.week, found.week_of).filter(|_| week),
        follows: found.i_follow.is_some(),
        follows_me: found.follows_me != 0,
        avatar: found.avatar,
        id: found.id,
        handle: found.handle,
        name: found.name,
        line: found.line,
        town: found.town,
    })
}

/// The profile with this handle, if the caller may see it.
pub async fn seen_by(call: &Call, caller: &Option<Caller>, handle: &str) -> Answer<Profile> {
    let found = account(call, "handle", handle).await?;
    let found = found.ok_or_else(|| Fail::new(Code::NotFound))?;
    let about = About::Person {
        id: &found.id,
        public: found.public(call.month()),
        blocked: between(call, caller, &found.id).await?,
    };
    may(who(caller).as_ref(), Action::See, about)?;
    found.profile()
}

/// Checks that the signed-in caller may do this to the account with this id.
pub async fn allowed(call: &Call, caller: &Option<Caller>, action: Action, id: &str) -> Answer<()> {
    let found = account(call, "id", id).await?;
    let found = found.ok_or_else(|| Fail::new(Code::NotFound))?;
    let about = About::Person {
        id: &found.id,
        public: found.public(call.month()),
        blocked: stands(call, caller, action, &found.id).await?,
    };
    Ok(may(who(caller).as_ref(), action, about)?)
}

/// Starts a write about another account: who is asking, and the write if it is still to be done.
async fn about_another(call: &mut Call) -> Answer<(Option<Caller>, Option<Write>)> {
    let caller = session::required(call).await?;
    let write = call.write(&caller, b"").await?;
    let new = !write.done;
    Ok((Some(caller), new.then_some(write)))
}

const FRIEND_CODE_LASTS_S: i64 = 600;

/// What a friend code of this account until then must end in. Half the hash is plenty for ten minutes,
/// and keeps the picture of it coarse enough to read across a room.
async fn friend_mac(call: &Call, id: &str, expires: i64) -> Answer<String> {
    let mut mac = web::keyed_hash(&call.env, "friend", &format!("{expires}.{id}")).await?;
    mac.truncate(32);
    Ok(mac)
}

/// A code to show someone: whoever reads it within ten minutes is a friend at once. Costs no database
/// write: the service knows its own codes by their mac. Only for those others can follow at all.
pub async fn friend_code(call: &mut Call) -> Answer {
    let caller = session::required(call).await?;
    call.limit("LIMIT_ACCOUNT", &caller.id).await?;
    if !caller.adult {
        return Err(Fail::new(Code::AdultsOnly));
    }
    let me = account(call, "id", &caller.id).await?;
    if !me.is_some_and(|me| me.public(call.month())) {
        return Err(Fail::new(Code::Forbidden));
    }
    let expires = call.now / 1000 + FRIEND_CODE_LASTS_S;
    reply::private(&FriendCode {
        code: format!("{expires}.{}", friend_mac(call, &caller.id, expires).await?),
        until: expires * 1000,
    })
}

/// Whether this is a code the account with this id showed, still good.
async fn shown_code(call: &Call, id: &str, code: Option<&str>) -> Answer<bool> {
    let Some((expires, mac)) = code.and_then(|code| check::friend_code(code, call.now / 1000))
    else {
        return Ok(false);
    };
    Ok(check::same(&friend_mac(call, id, expires).await?, mac))
}

const FOLLOW: &str = "INSERT INTO follows (account_id, other_id, n, shown) SELECT ?1, ?2, ?3, ?4
     WHERE NOT EXISTS (SELECT 1 FROM blocks WHERE account_id = ?1 AND other_id = ?2)
     AND NOT EXISTS (SELECT 1 FROM blocks WHERE account_id = ?2 AND other_id = ?1)";
const FOLLOW_AGAIN: &str =
    " ON CONFLICT (account_id, other_id) DO UPDATE SET shown = max(shown, excluded.shown)";

pub async fn follow(call: &mut Call, id: &str) -> Answer {
    let body = call.body(256).await?;
    let asked: Follow = if body.is_empty() {
        Follow::default()
    } else {
        web::parse(&body)?
    };
    let caller = session::required(call).await?;
    let write = call.write(&caller, &body).await?;
    if !write.done {
        let me = caller.id.clone();
        // A follow made under 18 stays out of the other's followers, also after turning 18, until
        // it is made again.
        let shown = i64::from(caller.adult);
        let caller = Some(caller);
        allowed(call, &caller, Action::Follow, id).await?;
        let n = call.order_number()?;
        // Asked again in the statement: a block may have arrived meanwhile.
        let query = format!("{FOLLOW}{FOLLOW_AGAIN}");
        let mut statements = vec![sql!(&call.db, &query, me, id, n, shown)?];
        // With the code the other one showed, they follow back in the same step: friends at once. Only
        // where they could have followed by themselves, and never past their own limit.
        if shown == 1 && shown_code(call, id, asked.code.as_deref()).await? {
            let them = Who { id, adult: true };
            let mine = account(call, "id", &me).await?;
            let about = About::Person {
                id: &me,
                public: mine.is_some_and(|mine| mine.public(call.month())),
                blocked: false,
            };
            if may(Some(&them), Action::Follow, about).is_ok() {
                let query = format!(
                    "{FOLLOW} AND ((SELECT following FROM accounts WHERE id = ?1) < 2000
                         OR EXISTS (SELECT 1 FROM follows WHERE account_id = ?1 AND other_id = ?2))
                     {FOLLOW_AGAIN}"
                );
                statements.push(sql!(&call.db, &query, id, me, n + 1, 1_i64)?);
            }
        }
        store::once(&call.db, &write, call.now, statements).await?;
    }
    reply::done()
}

pub async fn unfollow(call: &mut Call, id: &str) -> Answer {
    if let (Some(caller), Some(write)) = about_another(call).await? {
        let query = "SELECT count(*) AS n FROM follows WHERE account_id = ?1 AND other_id = ?2";
        if store::number(sql!(&call.db, query, caller.id, id)?).await? != 0 {
            let query = "DELETE FROM follows WHERE account_id = ?1 AND other_id = ?2";
            let mut statements = vec![sql!(&call.db, query, caller.id, id)?];
            statements.extend(meet::part(call, &caller.id, id).await?);
            store::once(&call.db, &write, call.now, statements).await?;
        }
    }
    reply::done()
}

/// Blocking also ends following, both ways. The list keeps the name and handle only as they could be
/// seen at that moment, and any id can be blocked, so that neither tells anything.
pub async fn block(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    // Never stopped by the day's limit: it is how someone is got rid of.
    let write = call.write_to_end(&caller, b"").await?;
    if !check::id(id) {
        return Err(Fail::new(Code::NotFound));
    }
    let me = caller.id.clone();
    // Past the limit only what is there to block is written, and only once.
    let new = !write.done && {
        let query = "SELECT count(*) AS n FROM accounts WHERE id = ?2
                     AND NOT EXISTS (SELECT 1 FROM blocks WHERE account_id = ?1 AND other_id = ?2)";
        !write.over || store::number(sql!(&call.db, query, caller.id, id)?).await? != 0
    };
    if new {
        let caller = Some(caller);
        may(who(&caller).as_ref(), Action::Block, itself(id))?;
        let (handle, name, avatar) = match seen_id(call, &caller, id).await? {
            Some(seen) => (seen.handle, seen.name, seen.avatar),
            None => (None, String::new(), String::new()),
        };
        let block = "INSERT INTO blocks (account_id, other_id, n, handle, name, avatar)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6) ON CONFLICT (account_id, other_id) DO NOTHING";
        let unfollow = "DELETE FROM follows WHERE (account_id = ?1 AND other_id = ?2)
                        OR (account_id = ?2 AND other_id = ?1)";
        let mut statements = vec![
            sql!(
                &call.db,
                block,
                me,
                id,
                call.order_number()?,
                handle,
                name,
                avatar
            )?,
            sql!(&call.db, unfollow, me, id)?,
        ];
        statements.extend(coach::part(&call.db, &me, id)?);
        statements.extend(meet::part(call, &me, id).await?);
        store::once(&call.db, &write, call.now, statements).await?;
    }
    // Also when sent again: emptying the store may have failed the first time.
    coach::reconcile(&call.env, &call.db).await;
    // Also when sent again: it may have failed here the first time.
    team::part(call, &me, id).await?;
    reply::done()
}

/// The account with this id, if the caller may see its profile now.
async fn seen_id(call: &Call, caller: &Option<Caller>, id: &str) -> Answer<Option<Account>> {
    let Some(found) = account(call, "id", id).await? else {
        return Ok(None);
    };
    let about = About::Person {
        id,
        public: found.public(call.month()),
        blocked: between(call, caller, id).await?,
    };
    let seen = may(who(caller).as_ref(), Action::See, about);
    Ok(seen.is_ok().then_some(found))
}

pub async fn unblock(call: &mut Call, id: &str) -> Answer {
    if let (Some(caller), Some(write)) = about_another(call).await? {
        let query = "SELECT count(*) AS n FROM blocks WHERE account_id = ?1 AND other_id = ?2";
        if store::number(sql!(&call.db, query, caller.id, id)?).await? != 0 {
            let query = "DELETE FROM blocks WHERE account_id = ?1 AND other_id = ?2";
            let delete = sql!(&call.db, query, caller.id, id)?;
            store::once(&call.db, &write, call.now, vec![delete]).await?;
        }
    }
    reply::done()
}

#[derive(Deserialize)]
struct Listed {
    id: String,
    handle: Option<String>,
    name: String,
    avatar: String,
    /// Only the friends list asks for it.
    #[serde(default)]
    may_name: i64,
    #[serde(default)]
    week: Option<String>,
    #[serde(default)]
    week_of: Option<String>,
    n: i64,
}

async fn list(call: &Call, query: &str) -> Answer {
    let caller = own(call).await?;
    let [at] = check::cursor(call.query("cursor")?.as_deref())?;
    let rows: Vec<Listed> = store::all(sql!(&call.db, query, caller.id, at)?).await?;
    reply::json(&store::page(
        rows,
        |r| r.n.to_string(),
        |r| Person {
            id: r.id,
            handle: r.handle,
            name: r.name,
            avatar: r.avatar,
            may_name: r.may_name != 0,
            week: shown::week(r.week, r.week_of),
        },
    ))
}

pub async fn following(call: &mut Call) -> Answer {
    list(call, include_str!("queries/following.sql")).await
}

/// Without those who followed while under 18.
pub async fn followers(call: &mut Call) -> Answer {
    list(call, include_str!("queries/followers.sql")).await
}

/// Those you follow who follow you back, each as the other can see: whom one may invite.
pub async fn friends(call: &mut Call) -> Answer {
    list(call, include_str!("queries/friends.sql")).await
}

#[derive(Deserialize)]
struct Counted {
    following: i64,
    followers: i64,
    blocked: i64,
}

pub async fn counts(call: &mut Call) -> Answer {
    let caller = own(call).await?;
    let query = include_str!("queries/counts.sql");
    let found = store::one::<Counted>(sql!(&call.db, query, caller.id)?).await?;
    let found = found.ok_or_else(|| Fail::new(Code::SignedOut))?;
    reply::private(&Counts {
        following: found.following,
        followers: found.followers,
        blocked: found.blocked,
    })
}

/// The other one no longer follows. Nothing tells them, and they can follow again.
pub async fn remove_follower(call: &mut Call, id: &str) -> Answer {
    let caller = session::required(call).await?;
    // Only takes away, so the day's limit does not stop it.
    let write = call.write_to_end(&caller, b"").await?;
    if !write.done {
        let query = "SELECT count(*) AS n FROM follows WHERE account_id = ?1 AND other_id = ?2";
        if store::number(sql!(&call.db, query, id, caller.id)?).await? != 0 {
            let query = "DELETE FROM follows WHERE account_id = ?1 AND other_id = ?2";
            let mut statements = vec![sql!(&call.db, query, id, caller.id)?];
            statements.extend(meet::part(call, &caller.id, id).await?);
            store::once(&call.db, &write, call.now, statements).await?;
        }
    }
    reply::done()
}

pub async fn blocked(call: &mut Call) -> Answer {
    list(call, include_str!("queries/blocked.sql")).await
}
