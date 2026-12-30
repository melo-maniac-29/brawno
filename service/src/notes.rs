//! Whose words a note on a shared exercise holds. The service keeps none of the client's words for
//! this, only marks: a fingerprint of each line they shared, and of each the trainer wrote.
use std::{
    cell::Cell,
    collections::{BTreeSet, HashSet},
};

/// Lines of notes kept from one request. Each one counts towards the day's items.
pub const PER_REQUEST: usize = 300;
/// Marks of each kind kept for one client. A line that cannot be marked is not kept.
pub const PER_CLIENT: usize = 2000;

/// A line shorter than this, in words or in letters, is only known again as a whole line, so that a
/// "no" of the client's does not take every line with that word.
const SHORT: (usize, usize) = (2, 8);
/// Places looked at for the client's lines in one request. A line past that is taken to hold one.
const WORK: usize = 4_000_000;
/// What a run of words is hashed with, so that the hash of any run of a line comes from two sums.
const BASE: u64 = 0x0000_0100_0000_01b3;

/// A word as it is compared: no case, and no punctuation around it.
fn plain(word: &str) -> String {
    word.trim_matches(|c: char| !c.is_alphanumeric())
        .to_lowercase()
}

fn words(line: &str) -> Vec<String> {
    line.split_whitespace()
        .map(plain)
        .filter(|w| !w.is_empty())
        .collect()
}

/// The sum at each word of a line, from none of them to all.
fn sums(words: &[String]) -> Vec<u64> {
    let fnv = |w: &String| {
        w.bytes().fold(0xcbf2_9ce4_8422_2325_u64, |h, b| {
            (h ^ u64::from(b)).wrapping_mul(BASE)
        })
    };
    std::iter::once(0)
        .chain(words.iter().scan(0_u64, |sum, word| {
            *sum = sum.wrapping_mul(BASE).wrapping_add(fnv(word));
            Some(*sum)
        }))
        .collect()
}

/// Cut to what the database keeps exactly.
fn cut(hash: u64) -> i64 {
    (hash & crate::coach::MOST_EXACT as u64) as i64
}

/// The mark of a line, and its number of words if it is looked for inside longer ones, else 0. None
/// for a line without words.
pub fn mark(line: &str) -> Option<(i64, usize)> {
    let words = words(line);
    let letters: usize = words.iter().map(|w| w.chars().count()).sum();
    let long = words.len() >= SHORT.0 && letters + words.len() > SHORT.1;
    let hash = cut(*sums(&words).last()?);
    (!words.is_empty()).then_some((hash, if long { words.len() } else { 0 }))
}

/// The lines of a note that have words.
pub fn lines(note: &str) -> usize {
    note.lines().filter(|l| mark(l).is_some()).count()
}

/// The client's lines, as far as they are known.
pub struct Theirs {
    pub marks: HashSet<i64>,
    /// Those looked for inside longer lines, and the numbers of words they have.
    within: HashSet<i64>,
    lengths: BTreeSet<usize>,
    work: Cell<usize>,
}

impl Default for Theirs {
    fn default() -> Theirs {
        Theirs {
            marks: HashSet::new(),
            within: HashSet::new(),
            lengths: BTreeSet::new(),
            work: Cell::new(WORK),
        }
    }
}

impl Theirs {
    pub fn add(&mut self, mark: i64, words: usize) {
        self.marks.insert(mark);
        if words != 0 {
            self.within.insert(mark);
            self.lengths.insert(words);
        }
    }

    /// Whether the line is one of the client's, or has one in it.
    fn holds(&self, line: &str) -> bool {
        let words = words(line);
        let sums = sums(&words);
        let count = words.len();
        if count == 0 {
            return false;
        }
        if self.marks.contains(&cut(sums[count])) {
            return true;
        }
        let places: usize = self.lengths.range(..=count).map(|n| count - n + 1).sum();
        let Some(left) = self.work.get().checked_sub(places) else {
            self.work.set(0);
            return true;
        };
        self.work.set(left);
        self.lengths.range(..=count).any(|&n| {
            let power = BASE.wrapping_pow(n as u32);
            sums.iter().zip(&sums[n..]).any(|(from, to)| {
                let run = to.wrapping_sub(from.wrapping_mul(power));
                self.within.contains(&cut(run))
            })
        })
    }

    /// The note without the lines that are the client's or have one of theirs in them. Such a line
    /// goes whole: cutting words out of advice can turn it around.
    pub fn without(&self, note: &str) -> String {
        let kept: Vec<&str> = note.lines().filter(|l| !self.holds(l)).collect();
        kept.join("\n")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn theirs(lines: &[&str]) -> Theirs {
        let mut found = Theirs::default();
        for (hash, words) in lines.iter().filter_map(|l| mark(l)) {
            found.add(hash, words);
        }
        found
    }

    #[test]
    fn a_line_holding_one_of_the_clients_goes_whole_and_no_other() {
        let theirs = theirs(&["Seat on 4", "bad knee", "no", "go slow"]);
        for (note, left) in [
            ("seat on 4", ""),
            ("Good: seat on 4, then go slow", ""),
            ("Careful (bad knee)!\nElbows in", "Elbows in"),
            ("Seat on 4.\n\nbad  KNEE\nNO!\nGo slow", ""),
            // Short ones only as a whole line: never is advice turned around.
            (
                "No jumping, no twisting\nDo not go slow",
                "No jumping, no twisting\nDo not go slow",
            ),
            // Whole words only.
            (
                "bad kneecap\nseat on 45\nseat on 5",
                "bad kneecap\nseat on 45\nseat on 5",
            ),
        ] {
            assert_eq!(theirs.without(note), left, "{note}");
        }
    }

    #[test]
    fn contrived_notes_cost_little_and_what_cannot_be_looked_through_goes() {
        let long = |n: usize| vec!["a"; n].join(" ");
        let lines: Vec<String> = (600..1200).map(long).collect();
        let theirs = theirs(&lines.iter().map(String::as_str).collect::<Vec<_>>());
        // None of theirs is in it, since it is shorter than all but it has a word too many.
        let note = format!("{} b", long(500));
        let started = std::time::Instant::now();
        for _ in 0..2000 {
            theirs.without(&note);
        }
        assert!(
            started.elapsed().as_millis() < 1000,
            "{:?}",
            started.elapsed()
        );
        assert_eq!(theirs.without(&long(10_000)), "");
        assert_eq!(
            theirs.without("elbows in"),
            "elbows in",
            "one short enough is still looked at"
        );
    }
}
