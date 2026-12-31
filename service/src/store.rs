//! The database. Every list query is a file in `queries/`, which the tests also read to check that it
//! uses an index.
use serde::de::DeserializeOwned;
use worker::{wasm_bindgen::JsValue, D1Database, D1PreparedStatement};

use brawno_api::{Code, Page, PAGE};

use crate::reply::{Answer, Fail};

/// A value bound to a query. D1 takes numbers, text and null.
pub trait Arg {
    fn js(&self) -> JsValue;
}

impl Arg for &str {
    fn js(&self) -> JsValue {
        JsValue::from_str(self)
    }
}

impl Arg for String {
    fn js(&self) -> JsValue {
        JsValue::from_str(self)
    }
}

impl Arg for i64 {
    // Every number stored here is far below what a JavaScript number holds exactly.
    fn js(&self) -> JsValue {
        JsValue::from_f64(*self as f64)
    }
}

impl<T: Arg> Arg for Option<T> {
    fn js(&self) -> JsValue {
        self.as_ref().map_or(JsValue::NULL, Arg::js)
    }
}

impl<T: Arg> Arg for &T {
    fn js(&self) -> JsValue {
        (*self).js()
    }
}

/// `sql!(db, "… ?1 …", first, …)`: a prepared statement with its values.
macro_rules! sql {
    ($db:expr, $query:expr $(, $value:expr)*) => {
        $crate::store::prepare($db, $query, &[$($crate::store::Arg::js(&$value)),*])
    };
}
pub(crate) use sql;

pub fn prepare(db: &D1Database, query: &str, values: &[JsValue]) -> Answer<D1PreparedStatement> {
    Ok(db.prepare(query).bind(values)?)
}

pub async fn one<T: DeserializeOwned>(statement: D1PreparedStatement) -> Answer<Option<T>> {
    Ok(statement.first::<T>(None).await?)
}

pub async fn all<T: DeserializeOwned>(statement: D1PreparedStatement) -> Answer<Vec<T>> {
    Ok(statement.all().await?.results()?)
}

/// The one number a `SELECT count(*) AS n` or `SELECT EXISTS (…) AS n` gives.
pub async fn number(statement: D1PreparedStatement) -> Answer<i64> {
    #[derive(serde::Deserialize)]
    struct Row {
        n: i64,
    }
    Ok(one::<Row>(statement).await?.map_or(0, |r| r.n))
}

/// A write the phone may send twice.
pub struct Write {
    pub account: String,
    pub id: String,
    /// What was asked, so that one id cannot mean two things.
    pub request: String,
    /// Done before: answer as then, and do nothing.
    pub done: bool,
    /// The day's writes are used up, and this one goes on because it takes away.
    pub over: bool,
}

pub async fn seen(db: &D1Database, write: &Write) -> Answer<bool> {
    #[derive(serde::Deserialize)]
    struct Row {
        request: String,
    }
    let query = "SELECT request FROM writes WHERE account_id = ?1 AND id = ?2";
    match one::<Row>(sql!(db, query, write.account, write.id)?).await? {
        None => Ok(false),
        Some(row) if row.request == write.request => Ok(true),
        Some(_) => Err(Fail::new(Code::WriteIdReused)),
    }
}

/// Runs the statements and notes the write in one transaction, so that it happens once. False if the
/// same write arriving beside this one did it.
pub async fn once(
    db: &D1Database,
    write: &Write,
    now: i64,
    statements: Vec<D1PreparedStatement>,
) -> Answer<bool> {
    let query = "INSERT INTO writes (account_id, id, request, at) VALUES (?1, ?2, ?3, ?4)";
    let mut batch = vec![sql!(
        db,
        query,
        write.account,
        write.id,
        write.request,
        now
    )?];
    batch.extend(statements);
    match db.batch(batch).await {
        Ok(_) => Ok(true),
        // The same write arriving twice at once: the other one did it.
        Err(_) if seen(db, write).await? => Ok(false),
        Err(e) => Err(e.into()),
    }
}

/// A page from rows fetched with one extra, to tell whether there is more.
pub fn page<R, T>(
    mut rows: Vec<R>,
    cursor: impl Fn(&R) -> String,
    item: impl Fn(R) -> T,
) -> Page<T> {
    let next = (rows.len() > PAGE).then(|| cursor(&rows[PAGE - 1]));
    rows.truncate(PAGE);
    Page {
        items: rows.into_iter().map(item).collect(),
        next,
    }
}
