//! Whose words a note on a shared exercise holds. The service keeps none of the client's words for
//! this, only marks: a fingerprint of each line they shared, and of each the trainer wrote.
use std::collections::{BTreeSet, HashSet};

/// Lines of notes kept from one request. Each one counts towards the day's items.
pub const PER_REQUEST: usize = 300;
/// Marks of each kind kept for one client. A line that cannot be marked is not kept.
pub const PER_CLIENT: usize = 2000;

/// A word as it is compared: no case, and no punctuation around it.
fn plain(word: &str) -> String {
    word.trim_matches(|c: char| !c.is_alphanumeric())
        .to_lowercase()
}

/// The same on every version: FNV-1a, cut to what the database keeps exactly.
fn fingerprint(words: &[String]) -> i64 {
    let hash = words
        .join(" ")
        .bytes()
        .fold(0xcbf2_9ce4_8422_2325_u64, |h, b| {
            (h ^ u64::from(b)).wrapping_mul(0x0000_0100_0000_01b3)
        });
    (hash & crate::coach::MOST_EXACT as u64) as i64
}

fn words(line: &str) -> Vec<String> {
    line.split_whitespace()
        .map(plain)
        .filter(|w| !w.is_empty())
        .collect()
}

/// The mark of a line and how many words it has. None for a line without words.
pub fn mark(line: &str) -> Option<(i64, usize)> {
    let words = words(line);
    (!words.is_empty()).then(|| (fingerprint(&words), words.len()))
}

/// The lines of a note that have words.
pub fn lines(note: &str) -> usize {
    note.lines().filter(|l| mark(l).is_some()).count()
}

/// The client's lines, as far as they are known.
#[derive(Default)]
pub struct Theirs {
    pub marks: HashSet<i64>,
    /// The numbers of words the marked lines have.
    pub lengths: BTreeSet<usize>,
}

impl Theirs {
    pub fn add(&mut self, mark: i64, words: usize) -> bool {
        self.lengths.insert(words);
        self.marks.insert(mark)
    }

    /// The note without the client's words, wherever they stand in it: a line of theirs is taken
    /// out also when others are written around it. A line with nothing left goes.
    pub fn without(&self, note: &str) -> String {
        let mut kept = Vec::new();
        for line in note.lines() {
            let tokens: Vec<&str> = line.split_whitespace().collect();
            let found: Vec<(usize, String)> = tokens
                .iter()
                .enumerate()
                .map(|(at, word)| (at, plain(word)))
                .filter(|(_, word)| !word.is_empty())
                .collect();
            let plain: Vec<String> = found.iter().map(|(_, w)| w.clone()).collect();
            let mut out = vec![false; tokens.len()];
            let mut from = 0;
            while from < plain.len() {
                let fits = self.lengths.iter().rev().copied().find(|n| {
                    plain
                        .get(from..from + n)
                        .is_some_and(|run| self.marks.contains(&fingerprint(run)))
                });
                match fits {
                    Some(n) => {
                        out[found[from].0..=found[from + n - 1].0].fill(true);
                        from += n;
                    }
                    None => from += 1,
                }
            }
            if !out.contains(&true) {
                kept.push(line.to_string());
                continue;
            }
            let rest: Vec<&str> = tokens
                .iter()
                .zip(out)
                .filter(|(_, out)| !out)
                .map(|(t, _)| *t)
                .collect();
            if rest.iter().any(|w| w.chars().any(char::is_alphanumeric)) {
                kept.push(rest.join(" "));
            }
        }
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
    fn the_clients_words_are_taken_out_and_only_they() {
        let theirs = theirs(&["Seat on 4", "bad knee"]);
        for (note, left) in [
            ("seat on 4", ""),
            ("Good: seat on 4, then go slow", "Good: then go slow"),
            ("Careful (bad knee)!\nElbows in", "Careful\nElbows in"),
            ("Seat on 4.\n\nbad  KNEE", ""),
            ("seat on 5, and the knees", "seat on 5, and the knees"),
        ] {
            assert_eq!(theirs.without(note), left, "{note}");
        }
    }
}
