//! The shipped exercises, as far as checking a plan needs them.
include!(concat!(env!("OUT_DIR"), "/catalog.rs"));

/// What [`fit_plan::read`] asks: whether this exercise is done for time, or None if there is none.
pub fn is_timed(id: &str) -> Option<bool> {
    let at = EXERCISES.binary_search_by_key(&id, |&(id, _)| id).ok()?;
    Some(EXERCISES[at].1)
}
