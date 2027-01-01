//! Which numbers a set that is still to be done is offered, from the plan and from last time.
use crate::{Kind, PlannedSet, SetType, Settings, StepUp, Values};

/// Working sets carry the training: they are what warm-up and drop sets are not.
pub(crate) fn is_working(set_type: SetType) -> bool {
    matches!(set_type, SetType::Normal | SetType::Failure)
}

/// Whether one set stands for the other from one time to the next.
pub(crate) fn alike(a: SetType, b: SetType) -> bool {
    a == b || is_working(a) && is_working(b)
}

/// How many of the sets before are of this kind.
pub(crate) fn place(before: &[SetType], set_type: SetType) -> usize {
    before.iter().filter(|&&t| alike(t, set_type)).count()
}

/// The done sets of an exercise in the latest finished workout with it, in order.
#[derive(Default)]
pub(crate) struct LastTime {
    pub sets: Vec<(SetType, Values)>,
    /// How many working sets that workout had planned for it, done or not.
    pub planned: usize,
}

impl LastTime {
    fn of(&self, set_type: SetType) -> impl DoubleEndedIterator<Item = &Values> {
        self.sets
            .iter()
            .filter(move |(t, _)| alike(*t, set_type))
            .map(|(_, v)| v)
    }

    /// The set of this kind at the same place, counting only those of its kind.
    pub fn same(&self, set_type: SetType, place: usize) -> Option<&Values> {
        self.of(set_type).nth(place)
    }

    /// The same, but a working set there was none of takes the last working one.
    pub fn for_set(&self, set_type: SetType, place: usize) -> Option<&Values> {
        self.same(set_type, place).or_else(|| {
            is_working(set_type)
                .then(|| self.of(set_type).next_back())
                .flatten()
        })
    }
}

/// The lowest and highest reps, if the set asks for a range.
pub(crate) fn range(target: &Values, reps_max: Option<i64>) -> Option<(i64, i64)> {
    let (low, top) = (target.reps?, reps_max?);
    (top > low).then_some((low, top))
}

/// A target stays, except that a range of reps takes those of last time, not below its lowest.
/// What has no target is as last time.
pub(crate) fn offer(target: Values, reps_max: Option<i64>, last: Option<&Values>) -> Values {
    let last = last.cloned().unwrap_or_default();
    let reps = match range(&target, reps_max) {
        Some((low, _)) => Some(last.reps.map_or(low, |n| n.max(low))),
        None => target.reps.or(last.reps),
    };
    Values {
        weight_grams: target.weight_grams.or(last.weight_grams),
        reps,
        duration_s: target.duration_s.or(last.duration_s),
        distance_m: target.distance_m.or(last.distance_m),
    }
}

/// `grams` as it can be loaded, when it was plainly logged in the other unit: 65 kg is 143.3 lb,
/// which no bar holds, so 142.5 lb. A weight that may have been typed in the person's unit stays.
pub(crate) fn loadable(grams: i64, pounds: bool) -> i64 {
    const POUND: f64 = 453.59237;
    let (unit, other, grain) = if pounds {
        (POUND, 1000.0, 2.5)
    } else {
        (1000.0, POUND, 0.5)
    };
    // As a screen shows it, and whether that is a whole number of quarters.
    let shown = |unit: f64| (grams as f64 / unit * 100.0).round() / 100.0;
    let quarters = |unit: f64| (shown(unit) * 4.0).fract() == 0.0;
    if grams <= 0 || quarters(unit) || !quarters(other) {
        return grams;
    }
    let round = (shown(unit) / grain).round().max(1.0) * grain;
    (round * unit).round() as i64
}

/// The weight one step above or below `grams`: what plus and minus, the offered increase and a
/// lighter day all go by. With no step chosen it is a small one for light weights, rounded to what
/// can be loaded in the person's unit. A chosen one is added to what is there as it is.
pub fn stepped_weight(grams: i64, pounds: bool, chosen: Option<i64>, up: bool) -> i64 {
    // Grams in a unit, the small and the usual step, where the usual one starts, and the finest
    // weight that can be loaded.
    let (unit, small, usual, from, grain) = if pounds {
        (453.59237, 2.5, 5.0, 20.0, 2.5)
    } else {
        (1000.0, 1.0, 2.5, 10.0, 0.5)
    };
    // As the screen shows it, so that 20 lb kept in whole grams is 20.
    let shown = |grams: i64| (grams as f64 / unit * 100.0).round() / 100.0;
    let at = shown(grams);
    let sign = if up { 1.0 } else { -1.0 };
    let next = match chosen.filter(|&step| step > 0) {
        Some(step) => at + sign * shown(step),
        None => {
            // Down from where the usual step starts is already a small one: 10 kg, then 9.
            let light = if up { at < from } else { at <= from };
            let step = if light { small } else { usual };
            ((at + sign * step) / grain).round() * grain
        }
    };
    ((next.max(0.0) * unit).round() as i64).min(1_000_000)
}

/// Whether it is time for more weight, or less help: every working set of last time was done, at
/// one weight, and reached the top of its range. `planned` are the working sets planned now;
/// `keep_weight` says their target weights count, which they do not for a stand-in.
pub(crate) fn step_up(
    kind: Kind,
    planned: &[&PlannedSet],
    keep_weight: bool,
    last: &LastTime,
    pounds: bool,
    chosen: Option<i64>,
) -> Option<StepUp> {
    if !matches!(
        kind,
        Kind::WeightReps | Kind::BodyweightAdded | Kind::BodyweightAssisted
    ) {
        return None;
    }
    let tops: Vec<i64> = planned
        .iter()
        .map(|p| {
            let fixed = keep_weight && p.target.weight_grams.is_some();
            range(&p.target, p.reps_max).filter(|_| !fixed).map(|r| r.1)
        })
        .collect::<Option<_>>()?;
    let done: Vec<&Values> = last.of(SetType::Normal).collect();
    if tops.is_empty() || done.len() < tops.len().max(last.planned) {
        return None;
    }
    let weight = done.first()?.weight_grams.filter(|&w| w > 0)?;
    let reps: Vec<i64> = done
        .iter()
        .enumerate()
        .map(|(i, set)| {
            let top = tops[i.min(tops.len() - 1)];
            set.reps
                .filter(|&n| n >= top && set.weight_grams == Some(weight))
        })
        .collect::<Option<_>>()?;
    // With help, more to do is less of it.
    let up = kind != Kind::BodyweightAssisted;
    let step = stepped_weight(weight, pounds, chosen, up) - weight;
    (step != 0).then_some(StepUp {
        last_weight_grams: weight,
        last_reps: reps,
        step_grams: step,
    })
}

/// What a set is offered when the next step is due: the new weight, from the bottom of the range.
pub(crate) fn stepped(target: Values, step: &StepUp) -> Values {
    Values {
        weight_grams: Some(step.last_weight_grams + step.step_grams),
        ..target
    }
}

const POUND: f64 = 453.59237;

/// What the empty bar weighs: the one chosen, or the usual one of the person's unit.
pub fn bar_weight(settings: &Settings) -> i64 {
    let usual = if settings.pounds {
        (45.0 * POUND).round() as i64
    } else {
        20_000
    };
    settings.bar_grams.filter(|&bar| bar > 0).unwrap_or(usual)
}

/// The plates for each side of a bar of `bar_grams` to make `total_grams`, heaviest first, in
/// grams: as few as can be, of those a gym has. Empty for the bar alone. None where the weight is
/// less than the bar, or the plates do not make it.
pub fn plates(total_grams: i64, bar_grams: i64, pounds: bool) -> Option<Vec<i64>> {
    // In hundredths of the unit, as the screen shows them: 45 lb kept in whole grams is 45.
    let (unit, sizes): (f64, &[i64]) = if pounds {
        (POUND, &[4500, 3500, 2500, 1000, 500, 250])
    } else {
        (1000.0, &[2500, 2000, 1500, 1000, 500, 250, 125])
    };
    let shown = |grams: i64| (grams as f64 / unit * 100.0).round() as i64;
    let both = shown(total_grams) - shown(bar_grams);
    if total_grams <= 0 || bar_grams <= 0 || both < 0 || both % 2 != 0 {
        return None;
    }
    let mut left = both / 2;
    let mut side = Vec::new();
    for &size in sizes {
        while left >= size {
            left -= size;
            side.push((size as f64 / 100.0 * unit).round() as i64);
        }
    }
    (left == 0).then_some(side)
}
