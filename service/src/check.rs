//! What the phone sends is checked here, before anything is done with it. No runtime is needed, so
//! these rules are also tested on their own.
use std::net::Ipv6Addr;

use brawno_api::{Born, Code, Link, ProfileEdit};
use serde::Deserialize;
use worker::Url;

use crate::reply::{Answer, Fail};

const LINKS: usize = 5;
/// Handles kept for pages of our own.
const RESERVED: &[&str] = &["about", "api", "help", "me"];

/// The month from which someone born then is surely 18, or why they can have no account. `now` and the
/// answer are months since year 0. Without the day, a birthday counts once its month is over.
pub fn adult_month(born: Born, now: i64) -> Answer<i64> {
    let month = i64::from(born.year) * 12 + i64::from(born.month) - 1;
    if born.year < 1900 || !(1..=12).contains(&born.month) || month > now {
        return Err(Fail::saying(
            Code::BadRequest,
            "The birth date is not valid",
        ));
    }
    if now <= month + 16 * 12 {
        return Err(Fail::new(Code::TooYoung));
    }
    Ok(month + 18 * 12 + 1)
}

/// Days since 1970 of a `YYYY-MM-DD` date that exists.
pub fn date(text: &str) -> Option<i64> {
    let b = text.as_bytes();
    let digits = |from: usize, to: usize| {
        let part = text.get(from..to)?;
        part.bytes().all(|c| c.is_ascii_digit()).then_some(())?;
        part.parse::<i64>().ok()
    };
    if b.len() != 10 || b[4] != b'-' || b[7] != b'-' {
        return None;
    }
    let (year, month, day) = (digits(0, 4)?, digits(5, 7)?, digits(8, 10)?);
    let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    let long = [
        31,
        28 + i64::from(leap),
        31,
        30,
        31,
        30,
        31,
        31,
        30,
        31,
        30,
        31,
    ];
    let most = *long.get(usize::try_from(month - 1).ok()?)?;
    if !(1..=most).contains(&day) {
        return None;
    }
    // Years start in March here, so that the leap day is the last one.
    let y = if month <= 2 { year - 1 } else { year };
    let of_year = (153 * ((month + 9) % 12) + 2) / 5 + day - 1;
    Some(y * 365 + y / 4 - y / 100 + y / 400 + of_year - 719_468)
}

/// The id of an account or a plan: 32 hexadecimal digits.
pub fn id(text: &str) -> bool {
    text.len() == 32 && text.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

pub fn write_id(text: &str) -> bool {
    (16..=64).contains(&text.len()) && text.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
}

pub fn handle(text: &str) -> bool {
    (3..=30).contains(&text.len())
        && text.starts_with(|c: char| c.is_ascii_lowercase())
        && text
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
        && !RESERVED.contains(&text)
        && !passes_for_ours(text)
}

/// Whether a handle could be taken for the app or its staff: it holds "brawno", or starts like staff,
/// also with `_` between the letters or digits standing in for them.
fn passes_for_ours(handle: &str) -> bool {
    let plain: String = handle
        .chars()
        .filter(|&c| c != '_')
        .map(|c| match c {
            '0' => 'o',
            // i, l and 1 look alike, so all are read as i, here and in the words below.
            '1' | 'l' => 'i',
            '2' => 'z',
            '3' => 'e',
            '4' => 'a',
            '5' => 's',
            '6' | '9' => 'g',
            '7' => 't',
            '8' => 'b',
            c => c,
        })
        .collect();
    plain.contains("brawno")
        || ["admin", "moderator", "officiai", "support"]
            .iter()
            .any(|word| plain.starts_with(word))
}

/// One line of text, trimmed, that shows what it holds.
fn line(value: &mut String, what: &str, longest: usize) -> Answer<()> {
    fit_plan::text(value, what, longest)
        .map_err(|e| Fail::saying(Code::BadRequest, e.to_string()))?;
    if value.contains('\n') {
        return Err(Fail::saying(
            Code::BadRequest,
            format!("The {what} is more than one line"),
        ));
    }
    Ok(())
}

/// An https address with a real host name, as it will be shown. A name in other letters (`xn--`) can
/// look exactly like another one, so it is refused.
pub fn web_address(text: &str) -> Option<String> {
    if text.len() > 200
        || !text.starts_with("https://")
        || !text.bytes().all(|b| b.is_ascii_graphic())
    {
        return None;
    }
    let url = Url::parse(text).ok()?;
    let named = url.domain().is_some_and(|d| {
        d.trim_end_matches('.').contains('.') && !d.split('.').any(|part| part.starts_with("xn--"))
    });
    // A name before an @ reads like the host and is not.
    (named && url.username().is_empty() && url.password().is_none()).then(|| url.to_string())
}

/// None, or `a1` and a small letter for each of its eleven choices. Which letters there are is the
/// app's own, so that a newer one can offer more.
fn avatar(text: &str) -> bool {
    let choices = text.strip_prefix("a1");
    text.is_empty()
        || choices.is_some_and(|c| c.len() == 11 && c.bytes().all(|b| b.is_ascii_lowercase()))
}

pub fn profile(mut edit: ProfileEdit) -> Answer<ProfileEdit> {
    let bad = |what: &str| Fail::saying(Code::BadRequest, what.to_string());
    line(&mut edit.name, "name", 50)?;
    line(&mut edit.line, "line about you", 160)?;
    line(&mut edit.town, "town", 60)?;
    if edit.name.is_empty() {
        return Err(bad("The name is missing"));
    }
    if edit.handle.as_deref().is_some_and(|h| !handle(h)) {
        return Err(bad(
            "A handle is 3 to 30 of a-z, 0-9 and _, and starts with a letter",
        ));
    }
    if edit.avatar.as_deref().is_some_and(|a| !avatar(a)) {
        return Err(bad("The avatar is not valid"));
    }
    if edit.links.len() > LINKS {
        return Err(bad("A profile has at most 5 links"));
    }
    for Link { url } in &mut edit.links {
        *url = web_address(url).ok_or_else(|| bad("A link must be a full https address"))?;
    }
    Ok(edit)
}

/// Where a list goes on: numbers joined with dots. None starts at the top.
pub fn cursor<const N: usize>(text: Option<&str>) -> Answer<[i64; N]> {
    let mut at = [9_000_000_000_000_000; N];
    let Some(text) = text else {
        return Ok(at);
    };
    let mut parts = text.split('.');
    for n in &mut at {
        let part = parts.next().and_then(|p| p.parse::<i64>().ok());
        // No larger one has ever been given out, and the database cannot take it.
        *n = part
            .ok_or_else(|| Fail::new(Code::BadRequest))?
            .clamp(0, crate::coach::MOST_EXACT);
    }
    match parts.next() {
        None => Ok(at),
        Some(_) => Err(Fail::new(Code::BadRequest)),
    }
}

/// What FTS5 is asked: every word as the start of a word in the title or description. Each word is
/// quoted, so nothing typed is read as a command. None if there is nothing to look for.
pub fn search(typed: &str, place: Option<&str>, days: Option<i64>) -> Option<String> {
    let words: Vec<String> = typed
        .split(|c: char| c.is_whitespace() || c.is_control() || c == '"')
        .filter(|w| w.chars().any(char::is_alphanumeric))
        .take(8)
        .map(|w| format!("\"{w}\"*"))
        .collect();
    if words.is_empty() {
        return None;
    }
    let mut asked = format!("{{title about}} : ({})", words.join(" AND "));
    if let Some(place) = place {
        asked += &format!(" AND tags : \"p{place}\"");
    }
    if let Some(days) = days {
        asked += &format!(" AND tags : \"d{days}\"");
    }
    Some(asked)
}

/// A nonce is `expiry.random.mac`. Gives what the mac is over, the mac and the expiry in seconds, if it
/// has not run out.
pub fn nonce(nonce: &str, now: i64) -> Option<(&str, &str, i64)> {
    let (signed, mac) = nonce.rsplit_once('.')?;
    let expires: i64 = signed.split_once('.')?.0.parse().ok()?;
    (now < expires).then_some((signed, mac, expires))
}

/// A friend code is `expiry.mac`. Gives the expiry in seconds and the mac, if it has not run out.
pub fn friend_code(code: &str, now: i64) -> Option<(i64, &str)> {
    let (expires, mac) = code.split_once('.')?;
    let expires: i64 = expires.parse().ok()?;
    (now < expires).then_some((expires, mac))
}

/// Compares without telling by its time how much was right.
pub fn same(one: &str, other: &str) -> bool {
    let differences = one
        .bytes()
        .zip(other.bytes())
        .fold(0, |d, (a, b)| d | (a ^ b));
    one.len() == other.len() && differences == 0
}

/// What an address is limited as. An IPv6 user usually has a whole network of 64 bits to pick from.
pub fn network(address: &str) -> String {
    match address.parse::<Ipv6Addr>() {
        Ok(v6) => match v6.to_ipv4_mapped() {
            Some(v4) => v4.to_string(),
            None => {
                let [a, b, c, d, ..] = v6.segments();
                format!("{a:x}:{b:x}:{c:x}:{d:x}::/64")
            }
        },
        Err(_) => address.to_string(),
    }
}

/// Seconds Google allows its keys to be kept, within reason.
pub fn max_age(cache_control: &str) -> i64 {
    let said = cache_control
        .split(',')
        .find_map(|part| part.trim().strip_prefix("max-age=")?.parse().ok());
    said.unwrap_or(0).clamp(300, 86_400)
}

/// Whether the keys we already have settle a question about one, in milliseconds. They do not once
/// they have run out, and a key id they lack makes us ask again, but not more than once a minute.
pub fn kept_keys_answer(found: bool, fetched: i64, until: i64, now: i64) -> bool {
    now < until && (found || now < fetched + 60_000)
}

/// Base64 as used in web tokens.
pub fn base64url(text: &str) -> Option<Vec<u8>> {
    let mut bytes = Vec::with_capacity(text.len() * 3 / 4);
    let (mut bits, mut held) = (0u32, 0u8);
    for c in text.bytes() {
        let value = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'-' => 62,
            b'_' => 63,
            _ => return None,
        };
        bits = (bits << 6) | u32::from(value);
        held += 6;
        if held >= 8 {
            held -= 8;
            bytes.push((bits >> held) as u8);
        }
    }
    (text.len() % 4 != 1).then_some(bytes)
}

#[derive(Debug, Deserialize)]
pub struct Claims {
    pub iss: String,
    pub aud: String,
    pub sub: String,
    #[serde(default)]
    pub nonce: String,
    pub iat: i64,
    pub exp: i64,
}

/// A token taken apart, not yet believed.
pub struct Jwt<'a> {
    pub kid: String,
    pub claims: Claims,
    pub signed: &'a str,
    pub signature: Vec<u8>,
}

/// Only RS256 is understood, so a token cannot choose a weaker way to be checked.
pub fn jwt(token: &str) -> Option<Jwt<'_>> {
    #[derive(Deserialize)]
    struct Header {
        alg: String,
        kid: String,
    }
    let (signed, signature) = token.rsplit_once('.')?;
    let (header, claims) = signed.split_once('.')?;
    let header: Header = serde_json::from_slice(&base64url(header)?).ok()?;
    if header.alg != "RS256" {
        return None;
    }
    Some(Jwt {
        kid: header.kid,
        claims: serde_json::from_slice(&base64url(claims)?).ok()?,
        signed,
        signature: base64url(signature)?,
    })
}

/// The account the token names, if Google made it for one of `clients` and it is current. `now` is
/// seconds since 1970. A minute of difference between clocks is allowed.
pub fn claims(claims: &Claims, clients: &str, now: i64) -> Option<String> {
    let issuer = matches!(
        claims.iss.as_str(),
        "https://accounts.google.com" | "accounts.google.com"
    );
    let ours = clients
        .split(',')
        .map(str::trim)
        .any(|c| !c.is_empty() && c == claims.aud);
    let current = claims.iat <= now + 60 && now < claims.exp.saturating_add(60);
    let named = !claims.sub.is_empty() && claims.sub.len() <= 255;
    (issuer && ours && current && named).then(|| claims.sub.clone())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn born(year: i32, month: u8, now: (i64, i64)) -> Result<i64, Code> {
        adult_month(Born { year, month }, now.0 * 12 + now.1 - 1).map_err(|f| f.code)
    }

    #[test]
    fn sixteen_and_eighteen_count_from_the_month_after_the_birthday() {
        assert_eq!(born(2010, 12, (2026, 12)), Err(Code::TooYoung));
        assert_eq!(born(2010, 12, (2027, 1)), Ok(2029 * 12));
        // Born in December 2008: adult from January 2027.
        assert_eq!(born(2008, 12, (2026, 12)), Ok(2027 * 12));
        assert_eq!(born(2027, 1, (2026, 12)), Err(Code::BadRequest));
        assert_eq!(born(1990, 0, (2026, 12)), Err(Code::BadRequest));
    }

    #[test]
    fn a_link_is_a_full_https_address_with_a_real_host() {
        assert_eq!(
            web_address("https://example.com/me?x=1").as_deref(),
            Some("https://example.com/me?x=1")
        );
        assert_eq!(
            web_address("https://EXAMPLE.com").as_deref(),
            Some("https://example.com/")
        );
        for bad in [
            "http://example.com",
            "javascript:alert(1)",
            "https:example.com",
            "https://",
            "https://localhost/x",
            "https://192.0.2.1/x",
            "https://[2001:db8::1]/",
            "https://bank.example@evil.example/",
            "https://user:pass@evil.example/",
            "https://exa mple.com",
            "https://ex\u{202e}ample.com",
            "https://аpple.com",
        ] {
            assert_eq!(web_address(bad), None, "{bad}");
        }
        assert_eq!(
            web_address(&format!("https://example.com/{}", "a".repeat(200))),
            None
        );
    }

    #[test]
    fn handles_are_small_letters_digits_and_underscores() {
        for good in [
            "abc",
            "a_1",
            "x23456789012345678901234567890",
            "badminton",
            "unofficial",
        ] {
            assert!(handle(good), "{good}");
        }
        for bad in [
            "ab",
            "1abc",
            "_abc",
            "Abc",
            "a-b",
            "a b",
            "ábc",
            "admin",
            "brawno",
            "x234567890123456789012345678901",
        ] {
            assert!(!handle(bad), "{bad}");
        }
    }

    #[test]
    fn a_cursor_is_exactly_its_numbers() {
        assert_eq!(cursor::<2>(Some("3.17")).unwrap(), [3, 17]);
        assert_eq!(cursor::<1>(None).unwrap(), [9_000_000_000_000_000]);
        for bad in ["", "1", "1.2.3", "a.b", "1.", "1.2;DROP"] {
            assert!(cursor::<2>(Some(bad)).is_err(), "{bad}");
        }
    }

    #[test]
    fn what_is_typed_is_only_ever_words_to_search_for() {
        assert_eq!(
            search("leg day", None, None).unwrap(),
            r#"{title about} : ("leg"* AND "day"*)"#
        );
        assert_eq!(
            search(" \"NEAR( OR tags:pgym* ", Some("none"), Some(3)).unwrap(),
            r#"{title about} : ("NEAR("* AND "OR"* AND "tags:pgym*"*) AND tags : "pnone" AND tags : "d3""#
        );
        assert_eq!(search("\" * ( ) - \u{0}", None, None), None);
    }

    #[test]
    fn base64url_reads_what_it_should_and_nothing_else() {
        assert_eq!(base64url("aGVsbG8").unwrap(), b"hello");
        assert_eq!(base64url("-_8").unwrap(), [0xfb, 0xff]);
        assert_eq!(base64url("a"), None);
        assert_eq!(base64url("ab+/"), None);
        assert_eq!(base64url("aGVsbG8="), None);
    }

    #[test]
    fn keys_are_kept_as_long_as_google_says_within_reason() {
        assert_eq!(max_age("public, max-age=19000, must-revalidate"), 19000);
        assert_eq!(max_age("max-age=1"), 300);
        assert_eq!(max_age("max-age=999999999"), 86400);
        assert_eq!(max_age(""), 300);
    }

    #[test]
    fn kept_keys_run_out_and_unknown_ids_wait_a_minute() {
        let answers = |found, now| kept_keys_answer(found, 1_000_000, 4_600_000, now);
        assert!(answers(true, 4_599_999));
        assert!(!answers(true, 4_600_000));
        assert!(answers(false, 1_059_999));
        assert!(!answers(false, 1_060_000));
    }

    #[test]
    fn dates_are_counted_from_1970_and_must_exist() {
        assert_eq!(date("1970-01-01"), Some(0));
        assert_eq!(date("2000-03-01"), Some(11_017));
        assert_eq!(date("2024-02-29"), Some(19_782));
        assert_eq!(date("2026-12-28"), Some(20_815));
        for not in [
            "2026-02-29",
            "2026-13-01",
            "2026-00-10",
            "2026-1-1",
            "+026-01-01",
            "today",
        ] {
            assert_eq!(date(not), None, "{not}");
        }
    }
}
