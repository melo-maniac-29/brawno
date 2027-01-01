//! Weeks, one-day changes, done and missed days, and weeks in a row.
mod common;
use common::*;
use fit_core::*;

const DAY: i64 = 86_400_000;
/// Stands for the local start of Monday 28 December 2026: this week crosses the year end.
const MONDAY: i64 = 1_798_416_000_000;
const DATES: [&str; 7] = [
    "2026-12-28",
    "2026-12-29",
    "2026-12-30",
    "2026-12-31",
    "2027-01-01",
    "2027-01-02",
    "2027-01-03",
];

const NEXT_DATES: [&str; 7] = [
    "2027-01-04",
    "2027-01-05",
    "2027-01-06",
    "2027-01-07",
    "2027-01-08",
    "2027-01-09",
    "2027-01-10",
];

fn overview(s: &Store, today: u8) -> WeekOverview {
    let text = |dates: [&str; 7]| dates.map(String::from).to_vec();
    s.week_overview(starts(), text(DATES), text(NEXT_DATES), today)
        .unwrap()
}

fn starts() -> Vec<i64> {
    (0..8).map(|i| MONDAY + i * DAY).collect()
}

fn view(s: &Store, today: u8) -> Vec<DayPlan> {
    s.week_view(starts(), DATES.map(String::from).to_vec(), today)
        .unwrap()
}

/// Whether the person has a changed date from `today` on, as Today tells it.
fn changes(s: &Store, today: u8) -> bool {
    let o = overview(s, today);
    o.days[usize::from(today)..].iter().any(|d| d.changed) || !o.coming.is_empty()
}

fn missed(s: &Store, today: u8) -> Vec<u8> {
    let days = view(s, today);
    days.iter().filter(|d| d.missed).map(|d| d.day).collect()
}

fn planned(s: &Store) -> Vec<Option<i64>> {
    view(s, 0).iter().map(|d| d.routine_id).collect()
}

fn named(s: &mut Store, name: &str) -> i64 {
    s.save_routine(routine(name, vec![item("press", vec![plan(kg(20, 10))])]))
        .unwrap()
}

/// A week with these slots; the rest of the days are rest.
fn week(name: &str, slots: &[(usize, i64)]) -> Week {
    let mut days = vec![None; 7];
    for &(day, id) in slots {
        days[day] = Some(id);
    }
    Week {
        id: 0,
        name: name.into(),
        days,
        active: false,
    }
}

fn done_at(s: &mut Store, started_ms: i64) -> i64 {
    s.start_workout(None, started_ms).unwrap();
    s.add_exercises(vec!["press".into()]).unwrap();
    let set = s.active_workout().unwrap().unwrap().exercises[0].sets[0].id;
    s.set_values(set, kg(1, 3)).unwrap();
    s.complete_set(set, started_ms).unwrap();
    s.finish_workout("Done".into(), String::new(), started_ms + 1, false)
        .unwrap()
}

/// Push on Monday and Thursday, pull on Tuesday, active since Monday.
fn set_up(s: &mut Store) -> (i64, i64, i64) {
    let push = named(s, "Push");
    let pull = named(s, "Pull");
    let id = s
        .save_week(
            week("Mine", &[(0, push), (1, pull), (3, push)]),
            DATES[0].into(),
        )
        .unwrap();
    s.use_week(id, DATES[0].into()).unwrap();
    (id, push, pull)
}

#[test]
fn a_week_is_saved_changed_and_deleted() {
    let mut s = store();
    let push = named(&mut s, "Push");
    let mut new = week("  Mine  ", &[(0, push)]);
    // Only use_week makes a week active.
    new.active = true;
    let id = s.save_week(new, DATES[0].into()).unwrap();
    let mut saved = s.weeks().unwrap().remove(0);
    assert_eq!((saved.id, saved.name.as_str()), (id, "Mine"));
    assert_eq!(saved.days, week("", &[(0, push)]).days);
    assert!(!saved.active);
    assert!(s.settings().unwrap().welcomed);

    s.use_week(id, DATES[0].into()).unwrap();
    saved.days[2] = Some(push);
    saved.name = "Ours".into();
    assert_eq!(s.save_week(saved.clone(), DATES[0].into()).unwrap(), id);
    saved.active = true;
    assert_eq!(s.weeks().unwrap(), [saved]);

    s.delete_week(id).unwrap();
    assert!(s.weeks().unwrap().is_empty());
    assert_eq!(planned(&s), [None; 7]);
    assert_eq!(s.routines().unwrap().len(), 1);
}

#[test]
fn a_bad_week_or_date_is_refused_and_changes_nothing() {
    let mut s = store();
    let (id, push, _) = set_up(&mut s);
    let before = s.weeks().unwrap();

    let mut bad = week(" ", &[]);
    assert!(s.save_week(bad.clone(), DATES[0].into()).is_err());
    bad.name = "Short".into();
    bad.days.pop();
    assert!(s.save_week(bad.clone(), DATES[0].into()).is_err());
    assert!(s
        .save_week(week("Gone", &[(0, push), (1, 99)]), DATES[0].into())
        .is_err());
    let mut unknown = week("Unknown", &[]);
    unknown.id = 99;
    assert!(s.save_week(unknown, DATES[0].into()).is_err());
    let mut changed = before[0].clone();
    changed.name = "Half".into();
    changed.days[5] = Some(99);
    assert!(s.save_week(changed, DATES[0].into()).is_err());
    assert!(s.use_week(99, DATES[0].into()).is_err());
    assert!(s.delete_week(99).is_err());
    assert_eq!(s.weeks().unwrap(), before);

    for date in [
        "",
        "2026-1-02",
        "2026-13-01",
        "2026-12-32",
        "2026-00-10",
        "tomorrow!!",
    ] {
        assert!(s.set_date(date.into(), None).is_err(), "{date}");
        assert!(s.clear_date(date.into()).is_err(), "{date}");
        assert!(s.use_week(id, date.into()).is_err(), "{date}");
    }
    assert!(s.set_date(DATES[0].into(), Some(99)).is_err());

    let dates = || DATES.map(String::from).to_vec();
    assert!(s.week_view(starts()[..7].to_vec(), dates(), 0).is_err());
    assert!(s.week_view(starts(), dates()[..6].to_vec(), 0).is_err());
    assert!(s.week_view(starts(), dates(), 7).is_err());
    let mut back = starts();
    back.swap(2, 3);
    assert!(s.week_view(back, dates(), 0).is_err());
    let mut back = dates();
    back.swap(2, 3);
    assert!(s.week_view(starts(), back, 0).is_err());
}

#[test]
fn only_one_week_is_ever_active() {
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("a.db");
    let mut s = Store::open(path.to_str().unwrap()).unwrap();
    let one = s.save_week(week("One", &[]), DATES[0].into()).unwrap();
    let two = s.save_week(week("Two", &[]), DATES[0].into()).unwrap();
    let active = |s: &Store| -> Vec<i64> {
        let weeks = s.weeks().unwrap();
        weeks.iter().filter(|w| w.active).map(|w| w.id).collect()
    };
    assert!(active(&s).is_empty());
    s.use_week(one, DATES[0].into()).unwrap();
    s.use_week(two, DATES[1].into()).unwrap();
    assert_eq!(active(&s), [two]);
    // The database itself refuses a second one.
    let db = rusqlite::Connection::open(&path).unwrap();
    let second = db.execute(
        "UPDATE weeks SET active_since = '2026-12-28' WHERE id = ?1",
        [one],
    );
    assert!(second.is_err());
}

#[test]
fn a_day_is_done_by_any_workout_finished_that_started_on_it() {
    let mut s = store();
    set_up(&mut s);
    // The first and the last millisecond of days, around the year end.
    let first = done_at(&mut s, MONDAY);
    let late = done_at(&mut s, MONDAY + 4 * DAY - 1);
    let new_year = done_at(&mut s, MONDAY + 4 * DAY);
    done_at(&mut s, MONDAY - 1);
    done_at(&mut s, MONDAY + 7 * DAY);
    // A running one does not count.
    s.start_workout(None, MONDAY + DAY).unwrap();
    let days = view(&s, 6);
    let done: Vec<_> = days.iter().map(|d| d.done_workout).collect();
    assert_eq!(
        done,
        [
            Some(first),
            None,
            None,
            Some(late),
            Some(new_year),
            None,
            None
        ]
    );
    assert_eq!(days[3].date, "2026-12-31");
    assert_eq!(
        days.iter().map(|d| d.day).collect::<Vec<_>>(),
        [0, 1, 2, 3, 4, 5, 6]
    );
}

#[test]
fn another_time_zone_moves_a_workout_near_midnight_with_the_day_starts() {
    let mut s = store();
    set_up(&mut s);
    done_at(&mut s, MONDAY + DAY - 1);
    assert!(view(&s, 2)[0].done_workout.is_some());
    let east: Vec<i64> = starts().iter().map(|ms| ms - 3_600_000).collect();
    let days = s
        .week_view(east, DATES.map(String::from).to_vec(), 2)
        .unwrap();
    assert!(days[0].done_workout.is_none() && days[1].done_workout.is_some());
    assert!(days[0].missed && !days[1].missed);
}

#[test]
fn planned_days_before_today_that_are_not_done_are_missed() {
    let mut s = store();
    set_up(&mut s);
    assert_eq!(missed(&s, 0), [0u8; 0]);
    // Today and later are never missed, and neither are rest days.
    assert_eq!(missed(&s, 3), [0, 1]);
    done_at(&mut s, MONDAY + 5);
    assert_eq!(missed(&s, 6), [1, 3]);
}

#[test]
fn days_before_the_week_was_made_active_are_not_missed() {
    let mut s = store();
    let (id, ..) = set_up(&mut s);
    s.delete_week(id).unwrap();
    let push = named(&mut s, "Push");
    let every: Vec<_> = (0..7).map(|d| (d, push)).collect();
    let id = s.save_week(week("Daily", &every), DATES[0].into()).unwrap();
    s.use_week(id, DATES[3].into()).unwrap();
    assert_eq!(missed(&s, 3), [0u8; 0]);
    assert_eq!(missed(&s, 5), [3, 4]);
    // Using it again changes nothing.
    s.use_week(id, DATES[5].into()).unwrap();
    assert_eq!(missed(&s, 5), [3, 4]);
    // Without an active week nothing is missed, even a day that was changed.
    s.delete_week(id).unwrap();
    s.set_date(DATES[0].into(), Some(push)).unwrap();
    assert_eq!(missed(&s, 5), [0u8; 0]);
}

#[test]
fn a_change_for_one_date_leaves_the_week_alone() {
    let mut s = store();
    let (_, push, pull) = set_up(&mut s);
    let before = s.weeks().unwrap();
    s.set_date(DATES[0].into(), None).unwrap();
    s.set_date(DATES[1].into(), Some(push)).unwrap();
    s.set_date(DATES[2].into(), Some(push)).unwrap();
    s.set_date(DATES[2].into(), Some(pull)).unwrap();
    let days = view(&s, 4);
    let shown: Vec<_> = days.iter().map(|d| (d.routine_id, d.changed)).collect();
    assert_eq!(shown[0], (None, true));
    assert_eq!(shown[1], (Some(push), true));
    assert_eq!(shown[2], (Some(pull), true));
    assert_eq!(shown[3], (Some(push), false));
    // A date changed to rest is not missed, one changed to a workout is.
    assert_eq!(missed(&s, 4), [1, 2, 3]);
    assert_eq!(s.weeks().unwrap(), before);

    s.clear_date(DATES[0].into()).unwrap();
    s.clear_date(DATES[0].into()).unwrap();
    assert_eq!(view(&s, 0)[0].routine_id, Some(push));
    assert!(!view(&s, 0)[0].changed);
}

#[test]
fn replacing_a_week_clears_changes_from_today_and_leaves_a_running_workout() {
    let mut s = store();
    let (old, push, pull) = set_up(&mut s);
    for date in [DATES[1], DATES[2], DATES[5]] {
        s.set_date(date.into(), Some(pull)).unwrap();
    }
    let running = s.start_workout(Some(push), MONDAY + 2 * DAY).unwrap();
    let new = s
        .save_week(week("New", &[(4, pull)]), DATES[0].into())
        .unwrap();
    s.use_week(new, DATES[2].into()).unwrap();

    assert_eq!(s.active_workout().unwrap(), Some(running));
    let days = view(&s, 2);
    let changed: Vec<_> = days.iter().filter(|d| d.changed).map(|d| d.day).collect();
    assert_eq!(changed, [1]);
    assert_eq!(days[1].routine_id, Some(pull));
    assert_eq!(days[5].routine_id, None);
    assert_eq!(missed(&s, 2), [0u8; 0]);
    // The old one is kept and can come back.
    assert_eq!(s.weeks().unwrap().len(), 2);
    s.use_week(old, DATES[2].into()).unwrap();
    assert_eq!(view(&s, 2)[3].routine_id, Some(push));
}

#[test]
fn a_routine_in_several_slots_is_edited_and_deleted_everywhere() {
    let mut s = store();
    let (_, push, pull) = set_up(&mut s);
    s.save_week(week("Other", &[(2, push), (3, pull)]), DATES[0].into())
        .unwrap();
    s.set_date(DATES[5].into(), Some(push)).unwrap();
    let before = s.weeks().unwrap();

    let mut edited = s.routines().unwrap().remove(0);
    edited.name = "Heavy push".into();
    s.save_routine(edited).unwrap();
    s.move_routine(push, 1).unwrap();
    assert_eq!(s.weeks().unwrap(), before);

    s.delete_routine(push).unwrap();
    let weeks = s.weeks().unwrap();
    assert_eq!(weeks[0].days, week("", &[(1, pull)]).days);
    assert_eq!(weeks[1].days, week("", &[(3, pull)]).days);
    assert!(weeks[0].active);
    let changed = &view(&s, 6)[5];
    assert_eq!(
        (changed.routine_id, changed.changed, changed.missed),
        (None, true, false)
    );
}

#[test]
fn weeks_in_a_row_ends_this_week_or_last_week() {
    let mut s = store();
    let weeks = |n: i64| (0..n).map(|i| MONDAY - i * 7 * DAY).collect::<Vec<_>>();
    assert_eq!(s.weeks_in_a_row(weeks(10)).unwrap(), 0);
    assert_eq!(s.weeks_in_a_row(vec![]).unwrap(), 0);
    // Two weeks ago is too long ago.
    done_at(&mut s, MONDAY - 14 * DAY);
    assert_eq!(s.weeks_in_a_row(weeks(10)).unwrap(), 0);
    // Last week, its very end, and the week before.
    done_at(&mut s, MONDAY - 1);
    assert_eq!(s.weeks_in_a_row(weeks(10)).unwrap(), 2);
    done_at(&mut s, MONDAY);
    done_at(&mut s, MONDAY + DAY);
    assert_eq!(s.weeks_in_a_row(weeks(10)).unwrap(), 3);
    // A week without a workout ends the run.
    done_at(&mut s, MONDAY - 36 * DAY);
    assert_eq!(s.weeks_in_a_row(weeks(10)).unwrap(), 3);
    // No more than it was asked about.
    assert_eq!(s.weeks_in_a_row(weeks(2)).unwrap(), 2);
    let mut back = weeks(3);
    back.reverse();
    assert!(s.weeks_in_a_row(back).is_err());
}

#[test]
fn a_plan_becomes_the_active_week_with_its_own_exercises() {
    let mut ana = store();
    let mine = ana
        .create_exercise(NewExercise {
            name: "Towel press".into(),
            kind: Kind::WeightReps,
            muscle: "Chest".into(),
            clip_id: None,
        })
        .unwrap()
        .id;
    ana.save_routine(routine("A", vec![item(&mine, vec![plan(kg(20, 10))])]))
        .unwrap();
    let json = ana
        .write_plan(Plan {
            title: "Mine".into(),
            about: String::new(),
            author: String::new(),
            place: Place::Gym,
            days: 2,
            week: vec![],
            routines: ana.routines().unwrap(),
        })
        .unwrap();

    let mut s = store();
    let (old, push, _) = set_up(&mut s);
    s.set_date(DATES[4].into(), Some(push)).unwrap();
    let read = s.read_plan(&json).unwrap();
    let days = vec![None, None, Some(0), None, None, Some(0), None];
    let id = s
        .use_plan_week(
            "Theirs".into(),
            read.routines,
            days,
            DATES.map(String::from).to_vec(),
            DATES[2].into(),
        )
        .unwrap();

    let added = s.routines().unwrap().pop().unwrap();
    assert_eq!(added.name, "A");
    assert_eq!(s.exercises("towel", None).unwrap().len(), 1);
    let weeks = s.weeks().unwrap();
    assert_eq!(weeks.len(), 2);
    assert_eq!((weeks[0].id, weeks[0].active), (old, false));
    assert_eq!((weeks[1].id, weeks[1].active), (id, true));
    assert_eq!(
        weeks[1].days,
        week("", &[(2, added.id), (5, added.id)]).days
    );
    assert_eq!(view(&s, 4)[4].routine_id, None);
    assert_eq!(missed(&s, 4), [2]);
}

#[test]
fn using_a_plan_week_is_all_or_nothing() {
    let mut s = store();
    set_up(&mut s);
    s.set_date(DATES[4].into(), None).unwrap();
    let before = (s.weeks().unwrap(), s.routines().unwrap(), view(&s, 0));
    let good = routine("A", vec![item("press", vec![plan(kg(20, 10))])]);
    let bad = routine("B", vec![item("nope", vec![])]);
    let rest = || vec![None; 7];
    for (name, routines, days, date) in [
        ("Plan", vec![good.clone(), bad], rest(), DATES[0]),
        (" ", vec![good.clone()], rest(), DATES[0]),
        ("Plan", vec![good.clone()], vec![None; 6], DATES[0]),
        ("Plan", vec![good.clone()], vec![Some(1); 7], DATES[0]),
        ("Plan", vec![good.clone()], rest(), "today"),
    ] {
        let said = s.use_plan_week(
            name.into(),
            routines,
            days,
            DATES.map(String::from).to_vec(),
            date.into(),
        );
        assert!(said.is_err());
        assert_eq!(
            (s.weeks().unwrap(), s.routines().unwrap(), view(&s, 0)),
            before
        );
    }
}

fn done_as(s: &mut Store, routine: i64, started_ms: i64) {
    s.start_workout(Some(routine), started_ms).unwrap();
    finish_all(s, started_ms + 2);
}

#[test]
fn a_missed_day_is_made_up_by_the_same_routine_later_that_week() {
    let mut s = store();
    let (_, push, pull) = set_up(&mut s);
    assert_eq!(missed(&s, 3), [0, 1]);
    // Pull on Wednesday makes up Tuesday only. A workout without a routine makes up nothing.
    done_as(&mut s, pull, MONDAY + 2 * DAY);
    done_at(&mut s, MONDAY + 2 * DAY + 5);
    assert_eq!(missed(&s, 3), [0]);
    done_as(&mut s, push, MONDAY + 2 * DAY + 10);
    assert_eq!(missed(&s, 3), [0u8; 0]);
    // The day itself is still not done.
    assert_eq!(view(&s, 3)[0].done_workout, None);
    // That one workout is used for Monday, so Thursday is still missed.
    assert_eq!(missed(&s, 4), [3]);
    // Up to now: nothing after today counts.
    assert_eq!(missed(&s, 1), [0]);
}

#[test]
fn a_workout_counts_for_its_own_planned_day_first() {
    let mut s = store();
    let (_, push, _) = set_up(&mut s);
    done_as(&mut s, push, MONDAY + 3 * DAY);
    assert_eq!(missed(&s, 4), [0, 1]);
    // A second one on the same day is free for Monday.
    done_as(&mut s, push, MONDAY + 3 * DAY + 10);
    assert_eq!(missed(&s, 4), [1]);

    // The same for a date changed to that routine.
    let mut s = store();
    let (_, push, _) = set_up(&mut s);
    s.set_date(DATES[2].into(), Some(push)).unwrap();
    done_as(&mut s, push, MONDAY + 2 * DAY);
    assert_eq!(missed(&s, 4), [0, 1, 3]);
    done_as(&mut s, push, MONDAY + 4 * DAY);
    assert_eq!(missed(&s, 5), [1, 3]);
}

#[test]
fn an_earlier_workout_or_another_week_makes_up_nothing() {
    let mut s = store();
    let (_, push, _) = set_up(&mut s);
    // Extra ones before Thursday, and one next Monday.
    done_as(&mut s, push, MONDAY);
    done_as(&mut s, push, MONDAY + 10);
    done_as(&mut s, push, MONDAY + 2 * DAY);
    done_as(&mut s, push, MONDAY + 7 * DAY);
    assert_eq!(missed(&s, 6), [1, 3]);
}

#[test]
fn changing_the_days_of_the_active_week_counts_missed_days_from_today() {
    let mut s = store();
    let (id, push, pull) = set_up(&mut s);
    let other = s.save_week(week("Other", &[]), DATES[0].into()).unwrap();
    let mut mine = s.weeks().unwrap().remove(0);

    // A rename, or another week, changes nothing.
    mine.name = "Renamed".into();
    s.save_week(mine.clone(), DATES[2].into()).unwrap();
    let mut inactive = s.weeks().unwrap().remove(1);
    assert_eq!(inactive.id, other);
    inactive.days[0] = Some(pull);
    s.save_week(inactive, DATES[2].into()).unwrap();
    assert_eq!(missed(&s, 3), [0, 1]);

    // Wednesday gets a workout: Monday and Tuesday are no longer counted.
    mine.days[2] = Some(push);
    assert!(s.save_week(mine.clone(), "today".into()).is_err());
    assert_eq!(missed(&s, 3), [0, 1]);
    assert_eq!(s.save_week(mine, DATES[2].into()).unwrap(), id);
    assert_eq!(missed(&s, 3), [2]);
}

/// A week of `push` on Monday and Thursday and `legs` on Wednesday, three sets each, in use.
fn with_legs(s: &mut Store, extra: Vec<RoutineExercise>) -> (i64, i64) {
    let three = |id: &str| item(id, vec![plan(kg(20, 10)); 3]);
    let push = s
        .save_routine(routine("Push", vec![three("press")]))
        .unwrap();
    let mut exercises = vec![three("squat")];
    exercises.extend(extra);
    let legs = s.save_routine(routine("Legs", exercises)).unwrap();
    let id = s
        .save_week(
            week("Mine", &[(0, push), (2, legs), (3, push)]),
            DATES[0].into(),
        )
        .unwrap();
    s.use_week(id, DATES[0].into()).unwrap();
    (push, legs)
}

fn low(s: &Store, today: u8) -> Option<(String, Option<u8>, Option<String>)> {
    s.low_group(starts(), DATES.map(String::from).to_vec(), today)
        .unwrap()
        .map(|l| (l.group, l.day, l.routine))
}

/// A workout of `sets` done sets of one exercise.
fn trained(s: &mut Store, started_ms: i64, exercise: &str, sets: usize) {
    s.start_workout(None, started_ms).unwrap();
    let mut w = s.add_exercises(vec![exercise.into()]).unwrap();
    while w.exercises[0].sets.len() < sets {
        w = s.add_set(w.exercises[0].id).unwrap();
    }
    for set in w.exercises[0].sets.iter().take(sets) {
        s.set_values(set.id, kg(20, 10)).unwrap();
        s.complete_set(set.id, started_ms).unwrap();
    }
    s.finish_workout("Done".into(), String::new(), started_ms + 1, false)
        .unwrap();
}

#[test]
fn what_is_low_is_said_with_the_day_that_trains_it() {
    let mut s = store();
    with_legs(&mut s, vec![]);
    // Nothing done yet: everything is low, which says nothing.
    assert_eq!(low(&s, 0), None);
    trained(&mut s, MONDAY, "press", 3);
    assert_eq!(
        low(&s, 1),
        Some(("Legs".into(), Some(2), Some("Legs".into())))
    );
    // Its day has passed and no other one trains it.
    assert_eq!(low(&s, 4), Some(("Legs".into(), None, None)));
    // Half as much as the most trained is not low.
    trained(&mut s, MONDAY + DAY, "squat", 2);
    assert_eq!(low(&s, 1), None);
}

#[test]
fn what_the_week_barely_trains_is_never_low() {
    let mut s = store();
    with_legs(&mut s, vec![item("row", vec![plan(kg(20, 10))])]);
    trained(&mut s, MONDAY, "press", 3);
    trained(&mut s, MONDAY + DAY, "squat", 3);
    assert_eq!(
        low(&s, 2),
        None,
        "one set of back is not what the week is for"
    );
}

#[test]
fn nothing_is_low_without_a_week_in_use() {
    let mut s = store();
    trained(&mut s, MONDAY, "press", 3);
    assert_eq!(low(&s, 1), None);
    let (push, _) = with_legs(&mut s, vec![]);
    s.delete_week(s.weeks().unwrap()[0].id).unwrap();
    // A single changed day is not a week.
    s.set_date(DATES[2].into(), Some(push)).unwrap();
    assert_eq!(low(&s, 1), None);
}

#[test]
fn a_made_up_day_says_so() {
    let mut s = store();
    let push = named(&mut s, "Push");
    let id = s
        .save_week(week("Mine", &[(0, push), (2, push)]), DATES[0].into())
        .unwrap();
    s.use_week(id, DATES[0].into()).unwrap();
    s.start_workout(Some(push), MONDAY + DAY).unwrap();
    let set = s.active_workout().unwrap().unwrap().exercises[0].sets[0].id;
    s.complete_set(set, MONDAY + DAY + 1).unwrap();
    s.finish_workout("Push".into(), String::new(), MONDAY + DAY + 2, false)
        .unwrap();
    let days = view(&s, 4);
    let flags = |d: &DayPlan| (d.made_up, d.missed);
    assert_eq!(flags(&days[0]), (true, false), "made up on Tuesday");
    assert_eq!(flags(&days[1]), (false, false), "done itself");
    assert_eq!(flags(&days[2]), (false, true), "one workout, one day");
}

#[test]
fn a_suggested_week_spreads_the_routines() {
    let mut s = store();
    assert!(s.suggest_week().is_err(), "nothing to spread");
    let ids: Vec<i64> = ["A", "B", "C"].map(|n| named(&mut s, n)).to_vec();
    let week = s.suggest_week().unwrap();
    assert_eq!(
        (week.id, week.active, week.name.as_str()),
        (0, false, "My plan")
    );
    let (a, b, c) = (Some(ids[0]), Some(ids[1]), Some(ids[2]));
    assert_eq!(week.days, [a, None, b, None, c, None, None]);
    for n in 4..10 {
        named(&mut s, &n.to_string());
    }
    let days = s.suggest_week().unwrap().days;
    assert!(days.iter().all(Option::is_some), "a week holds seven");
}

#[test]
fn a_routine_is_kept_once() {
    let mut s = store();
    let arms = routine("Arms", vec![item("press", vec![plan(kg(20, 10))])]);
    let id = s.keep_routine(arms.clone()).unwrap();
    assert_eq!(s.keep_routine(arms.clone()).unwrap(), id);
    assert!(s.keep_routine(routine(" ", vec![])).is_err());
    assert_eq!(s.routines().unwrap().len(), 1);
}

#[test]
fn a_routine_with_other_numbers_or_exercises_is_saved_beside_the_old_one() {
    let mut s = store();
    let arms = routine("Arms", vec![item("press", vec![plan(kg(20, 10))])]);
    let id = s.keep_routine(arms.clone()).unwrap();
    let heavier = routine("Arms", vec![item("press", vec![plan(kg(20, 8))])]);
    let second = s.keep_routine(heavier.clone()).unwrap();
    assert_ne!(second, id);
    let other = routine("Arms", vec![item("row", vec![plan(kg(20, 10))])]);
    s.keep_routine(other.clone()).unwrap();
    let names =
        |s: &Store| -> Vec<String> { s.routines().unwrap().into_iter().map(|r| r.name).collect() };
    assert_eq!(names(&s), ["Arms", "Arms (2)", "Arms (3)"]);
    // Each is found again under the name it was given.
    assert_eq!(s.keep_routine(heavier).unwrap(), second);
    assert_eq!(s.keep_routine(arms.clone()).unwrap(), id);
    assert_eq!(names(&s).len(), 3);
    assert_eq!(s.routines().unwrap()[0].exercises, arms.exercises);
}

#[test]
fn the_overview_holds_what_today_shows() {
    let mut s = store();
    let (_, push, pull) = set_up(&mut s);
    let spare = named(&mut s, "Spare");
    done_as(&mut s, push, MONDAY + 2 * DAY);
    let see = overview;
    let o = see(&s, 3);
    assert_eq!(o.days, view(&s, 3));
    assert!(o.week.as_ref().unwrap().active);
    let ids: Vec<i64> = o.routines.iter().map(|r| r.id).collect();
    assert!(ids.contains(&push) && ids.contains(&pull) && !ids.contains(&spare));
    let done = &o.done[0];
    assert_eq!((done.day, done.name.as_str(), done.sets), (2, "Push", 1));
    assert_eq!(done.picture.as_deref(), Some("press"));
    assert_eq!(done.ended_ms - done.started_ms, 2);
    // The next day with a workout after each day, into next week at its end.
    for (from, next) in o.next.iter().enumerate() {
        let next = next.unwrap();
        assert_eq!(next.this_week, usize::from(next.day) > from, "{from}");
    }
    let first_missed = o.days.iter().find(|d| d.missed).map(|d| d.day);
    assert_eq!(o.missed, first_missed);
    assert!(o.missed.is_some());
}

#[test]
fn without_a_week_the_overview_still_shows_changed_dates() {
    let mut s = store();
    let push = named(&mut s, "Push");
    let see = |s: &Store| overview(s, 1);
    assert!(!changes(&s, 1));
    s.set_date(DATES[0].into(), Some(push)).unwrap();
    assert!(!changes(&s, 1), "gone by");
    s.set_date(DATES[3].into(), Some(push)).unwrap();
    assert!(changes(&s, 1));
    let o = see(&s);
    assert!(o.week.is_none());
    assert!(o.days[3].changed);
    assert_eq!(o.routines.len(), 1);
    assert_eq!(o.next[1].map(|n| (n.day, n.routine_id)), Some((3, push)));
    assert_eq!(o.next[3], None);
}

#[test]
fn a_plan_is_saved_as_a_week_without_replacing_the_one_in_use() {
    let mut s = store();
    let (used, ..) = set_up(&mut s);
    s.set_date(DATES[3].into(), None).unwrap();
    let routines = vec![routine("A", vec![item("press", vec![plan(kg(20, 10))])])];
    let mut days = vec![None; 7];
    days[2] = Some(0);
    let id = s.save_plan_week("Later".into(), routines, days).unwrap();
    let weeks = s.weeks().unwrap();
    let saved = weeks.iter().find(|w| w.id == id).unwrap();
    assert!(!saved.active && saved.days[2].is_some());
    assert!(weeks.iter().find(|w| w.id == used).unwrap().active);
    assert!(changes(&s, 0));
}

#[test]
fn the_done_workout_of_a_day_is_the_planned_one_when_there_is_one() {
    let mut s = store();
    let (_, push, _) = set_up(&mut s);
    done_at(&mut s, MONDAY);
    let other = view(&s, 0)[0].done_workout;
    assert!(other.is_some() && !view(&s, 0)[0].planned_done);
    done_as(&mut s, push, MONDAY + 1);
    let day = view(&s, 0)[0].clone();
    assert!(day.planned_done);
    assert_ne!(day.done_workout, other);
}

#[test]
fn a_date_changed_after_its_workout_still_has_its_new_one_to_do() {
    let mut s = store();
    let (_, push, _) = set_up(&mut s);
    done_as(&mut s, push, MONDAY);
    assert!(view(&s, 0)[0].planned_done);
    let other = named(&mut s, "Chest");
    s.set_date(DATES[0].into(), Some(other)).unwrap();
    let day = view(&s, 0)[0].clone();
    assert!(!day.planned_done && day.done_workout.is_some());
}

#[test]
fn next_takes_changed_dates_of_next_week_into_account_with_and_without_a_week() {
    for with_week in [true, false] {
        let mut s = store();
        let push = if with_week {
            set_up(&mut s).1
        } else {
            named(&mut s, "Push")
        };
        let full = named(&mut s, "Full body");
        let next = |s: &Store| overview(s, 6).next[6].map(|n| (n.day, n.routine_id, n.this_week));
        let usual = with_week.then_some((0, push, false));
        assert_eq!(next(&s), usual, "{with_week}");

        s.set_date(NEXT_DATES[0].into(), Some(full)).unwrap();
        assert_eq!(next(&s), Some((0, full, false)), "{with_week}");
        let o = overview(&s, 6);
        assert_eq!(
            o.coming,
            [DateChange {
                date: NEXT_DATES[0].into(),
                routine_id: Some(full)
            }]
        );
        assert!(o.routines.iter().any(|r| r.id == full), "for its name");

        s.clear_date(NEXT_DATES[0].into()).unwrap();
        assert_eq!(next(&s), usual);
        assert_eq!(overview(&s, 6).coming, []);
    }
}

#[test]
fn a_date_made_rest_next_week_is_not_next_and_only_later_dates_are_coming() {
    let mut s = store();
    let (_, _, pull) = set_up(&mut s);
    s.set_date(NEXT_DATES[0].into(), None).unwrap();
    for date in [DATES[2], DATES[3]] {
        s.set_date(date.into(), Some(pull)).unwrap();
    }
    let o = overview(&s, 2);
    let dates: Vec<&str> = o.coming.iter().map(|c| c.date.as_str()).collect();
    assert_eq!(dates, [DATES[3], NEXT_DATES[0]], "not today or before");
    assert_eq!(o.coming[1].routine_id, None);
    assert_eq!(overview(&s, 6).next[6].map(|n| n.day), Some(1));
}

#[test]
fn a_plan_taken_twice_makes_no_second_week_or_routines() {
    let mut s = store();
    let plan = || {
        let routines = ["A", "B"]
            .map(|n| routine(n, vec![item("press", vec![plan(kg(20, 10))])]))
            .to_vec();
        let mut days = vec![None; 7];
        days[0] = Some(0);
        days[2] = Some(1);
        (routines, days)
    };
    let save = |s: &mut Store| {
        let (routines, days) = plan();
        s.save_plan_week("Later".into(), routines, days).unwrap()
    };
    let id = save(&mut s);
    assert_eq!(save(&mut s), id);
    assert_eq!(
        (s.weeks().unwrap().len(), s.routines().unwrap().len()),
        (1, 2)
    );

    // Using it takes the saved one, and starts it today also when it is in use already.
    let using = |s: &mut Store, today: &str| {
        let (routines, days) = plan();
        s.use_plan_week(
            "Later".into(),
            routines,
            days,
            DATES.map(String::from).to_vec(),
            today.into(),
        )
        .unwrap()
    };
    assert_eq!(using(&mut s, DATES[0]), id);
    s.set_date(DATES[3].into(), None).unwrap();
    assert_eq!(using(&mut s, DATES[2]), id);
    assert!(!changes(&s, 2));
    assert_eq!(
        (s.weeks().unwrap().len(), s.routines().unwrap().len()),
        (1, 2)
    );

    // Anything else about it makes it another one.
    let (mut routines, days) = plan();
    routines[1].exercises[0].notes = "Slowly".into();
    let other = s.save_plan_week("Later".into(), routines, days).unwrap();
    assert_ne!(other, id);
    assert_eq!(
        (s.weeks().unwrap().len(), s.routines().unwrap().len()),
        (2, 3)
    );
}

#[test]
fn changing_several_dates_is_all_or_nothing() {
    let mut s = store();
    let (_, push, _) = set_up(&mut s);
    let change = |date: &str, routine_id| DateChange {
        date: date.into(),
        routine_id,
    };
    let before = view(&s, 0);
    for bad in [change("today", None), change(DATES[4], Some(999))] {
        let said = s.set_dates(vec![change(DATES[3], Some(push)), bad]);
        assert!(said.is_err());
        assert_eq!(view(&s, 0), before);
    }
    s.set_dates(vec![change(DATES[3], Some(push)), change(DATES[4], None)])
        .unwrap();
    let days = view(&s, 0);
    assert_eq!((days[3].routine_id, days[3].changed), (Some(push), true));
    assert_eq!((days[4].routine_id, days[4].changed), (None, true));
}

/// Takes a week of these workouts, each with `sets` working sets of its exercise, on these slots.
fn take_up(s: &mut Store, slots: &[(usize, &str, &str)], sets: usize, today: &str) {
    let routines = slots
        .iter()
        .map(|&(_, name, id)| routine(name, vec![item(id, vec![plan(kg(20, 10)); sets])]))
        .collect();
    let mut days = vec![None; 7];
    for (i, &(day, ..)) in slots.iter().enumerate() {
        days[day] = Some(i as u32);
    }
    let week = DATES.map(String::from).to_vec();
    s.use_plan_week("Plan".into(), routines, days, week, today.into())
        .unwrap();
}

/// The names of the workouts on the days of this week.
fn called(s: &Store, today: u8) -> Vec<Option<String>> {
    let routines = s.routines().unwrap();
    let name = |id| {
        routines
            .iter()
            .find(|r| Some(r.id) == id)
            .map(|r| r.name.clone())
    };
    view(s, today).iter().map(|d| name(d.routine_id)).collect()
}

fn names(list: [&str; 7]) -> Vec<Option<String>> {
    list.map(|n| (!n.is_empty()).then(|| n.to_string()))
        .to_vec()
}

const THREE: &[(usize, &str, &str)] = &[(0, "A", "press"), (2, "B", "row"), (4, "C", "squat")];

#[test]
fn a_first_plan_taken_midweek_begins_with_its_first_workout() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[1]);
    assert_eq!(called(&s, 1), names(["", "", "A", "", "B", "", ""]));
    // It is how the plan began, not a change somebody made: nothing to take back is shown.
    assert!(view(&s, 1).iter().all(|d| !d.changed && !d.missed));
    let overview = overview(&s, 1);
    assert_eq!(overview.coming, vec![]);
    // From Monday it runs as written.
    assert_eq!(overview.week.unwrap().days.iter().flatten().count(), 3);

    // What somebody changes afterwards is theirs, and shown.
    s.set_date(DATES[4].into(), None).unwrap();
    assert!(view(&s, 1)[4].changed);
    assert_eq!(self::overview(&s, 1).coming.len(), 1);
}

#[test]
fn a_first_plan_keeps_its_days_when_nothing_was_passed() {
    for today in [DATES[0], DATES[5]] {
        let mut s = store();
        take_up(&mut s, THREE, 4, today);
        let monday = called(&s, 0);
        assert!(
            monday
                .iter()
                .flatten()
                .all(|n| monday.iter().flatten().filter(|m| *m == n).count() == 1),
            "{today}"
        );
    }
}

#[test]
fn a_plan_taken_after_training_runs_as_written() {
    let mut s = store();
    done_at(&mut s, MONDAY - DAY);
    take_up(&mut s, THREE, 4, DATES[1]);
    assert_eq!(called(&s, 1), names(["", "", "B", "", "C", "", ""]));
}

#[test]
fn another_plan_taken_before_any_training_also_begins_with_its_first_workout() {
    let mut s = store();
    take_up(&mut s, &[(0, "Old", "press")], 1, DATES[0]);
    take_up(&mut s, THREE, 4, DATES[1]);
    assert_eq!(called(&s, 1), names(["", "", "A", "", "B", "", ""]));
}

#[test]
fn a_first_plan_never_puts_one_muscle_on_two_days_in_a_row() {
    let slots = [(0, "A", "press"), (6, "B", "squat")];
    // Sunday would get Monday's chest, the day before Monday has it again.
    let mut s = store();
    take_up(&mut s, &slots, 4, DATES[1]);
    assert_eq!(called(&s, 1), names(["", "", "", "", "", "", "B"]));

    // Three sets are not hard.
    let mut s = store();
    take_up(&mut s, &slots, 3, DATES[1]);
    assert_eq!(called(&s, 1), names(["", "", "", "", "", "", "A"]));
}

#[test]
fn days_before_the_week_was_taken_into_use_are_not_training_days() {
    let mut s = store();
    let (a, b) = (named(&mut s, "A"), named(&mut s, "B"));
    let id = s
        .save_week(week("Plan", &[(0, a), (1, b), (4, a)]), DATES[0].into())
        .unwrap();
    // Something else was really trained on the Monday.
    done_at(&mut s, MONDAY + 3_600_000);
    let before = (s.weeks().unwrap(), s.weeks_in_a_row(vec![MONDAY]).unwrap());
    s.use_week(id, DATES[2].into()).unwrap();

    let days = view(&s, 3);
    let planned: Vec<_> = days.iter().map(|d| d.routine_id).collect();
    assert_eq!(planned, [None, None, None, None, Some(a), None, None]);
    assert!(days[0].done_workout.is_some());
    assert!(missed(&s, 6).contains(&4));
    assert_eq!(missed(&s, 3), [0u8; 0]);
    // The week itself, which is what is shared, and weeks in a row are as before.
    assert_eq!(s.weeks().unwrap()[0].days, before.0[0].days);
    assert_eq!(s.weeks_in_a_row(vec![MONDAY]).unwrap(), before.1);

    // A date changed by hand stands, also before that day.
    s.set_date(DATES[1].into(), Some(b)).unwrap();
    assert_eq!(view(&s, 3)[1].routine_id, Some(b));
}

/// The routine of that name.
fn id_of(s: &Store, name: &str) -> i64 {
    let routines = s.routines().unwrap();
    routines.iter().find(|r| r.name == name).unwrap().id
}

/// Which days of this week are shown as changed.
fn changed_days(s: &Store, today: u8) -> Vec<u8> {
    let days = view(s, today);
    days.iter().filter(|d| d.changed).map(|d| d.day).collect()
}

#[test]
fn a_plan_taken_while_the_phone_was_ahead_shows_its_week_once_the_date_is_right() {
    let mut s = store();
    let ahead = [
        "2027-03-01",
        "2027-03-02",
        "2027-03-03",
        "2027-03-04",
        "2027-03-05",
        "2027-03-06",
        "2027-03-07",
    ];
    let routines = ["A", "B", "C"]
        .map(|n| routine(n, vec![item("press", vec![plan(kg(20, 10))])]))
        .to_vec();
    let days = vec![Some(0), None, Some(1), None, Some(2), None, None];
    let week = ahead.map(String::from).to_vec();
    s.use_plan_week("Plan".into(), routines, days, week, ahead[1].into())
        .unwrap();
    assert_eq!(called(&s, 1), names(["A", "", "B", "", "C", "", ""]));
    // Nothing before the day it was taken was ever missed.
    assert_eq!(missed(&s, 6), [0u8; 0]);
}

#[test]
fn editing_the_days_of_the_week_removes_the_dates_the_app_made() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[1]);
    let a = id_of(&s, "A");
    // Somebody's own change stays.
    s.set_date(DATES[5].into(), Some(a)).unwrap();
    let mut mine = s.weeks().unwrap().remove(0);
    mine.days[4] = None;
    s.save_week(mine, DATES[1].into()).unwrap();
    assert_eq!(called(&s, 1), names(["", "", "B", "", "", "A", ""]));
    assert_eq!(changed_days(&s, 1), [5]);
}

#[test]
fn deleting_the_week_removes_the_dates_the_app_made() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[1]);
    let a = id_of(&s, "A");
    s.set_date(DATES[5].into(), Some(a)).unwrap();
    s.delete_week(s.weeks().unwrap()[0].id).unwrap();
    assert_eq!(called(&s, 1), names(["", "", "", "", "", "A", ""]));
    assert_eq!(changed_days(&s, 1), [5]);
}

#[test]
fn a_change_made_by_hand_is_never_taken_for_the_apps() {
    let mut s = store();
    done_at(&mut s, MONDAY - DAY);
    take_up(&mut s, THREE, 4, DATES[1]);
    // Just what a first week would have put there.
    let (a, b) = (id_of(&s, "A"), id_of(&s, "B"));
    s.set_date(DATES[2].into(), Some(a)).unwrap();
    s.set_date(DATES[4].into(), Some(b)).unwrap();
    assert_eq!(changed_days(&s, 1), [2, 4]);
    assert_eq!(overview(&s, 1).coming.len(), 2);
}

#[test]
fn undo_in_the_first_week_returns_to_how_the_week_began() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[1]);
    let began = names(["", "", "A", "", "B", "", ""]);
    let c = id_of(&s, "C");
    s.set_date(DATES[2].into(), Some(c)).unwrap();
    assert_eq!(changed_days(&s, 1), [2]);
    s.clear_date(DATES[2].into()).unwrap();
    assert_eq!(called(&s, 1), began);
    assert_eq!(changed_days(&s, 1), [0u8; 0]);

    // "Do it now": Wednesday's workout today, and Wednesday free.
    let change = |date: &str, routine_id| DateChange {
        date: date.into(),
        routine_id,
    };
    let a = id_of(&s, "A");
    s.set_dates(vec![change(DATES[1], Some(a)), change(DATES[2], None)])
        .unwrap();
    assert_eq!(changed_days(&s, 1), [1, 2]);
    s.clear_date(DATES[1].into()).unwrap();
    s.clear_date(DATES[2].into()).unwrap();
    assert_eq!(called(&s, 1), began);
}

#[test]
fn editing_a_routine_leaves_the_apps_dates_the_apps() {
    let mut s = store();
    let slots = [(0, "A", "press"), (2, "B", "row"), (3, "C", "squat")];
    take_up(&mut s, &slots, 4, DATES[1]);
    let began = names(["", "", "A", "B", "", "", ""]);
    assert_eq!(called(&s, 1), began);
    // Now it works hard what the day before it does.
    let mut b = s.routines().unwrap().remove(1);
    assert_eq!(b.name, "B");
    b.exercises = vec![item("press", vec![plan(kg(20, 10)); 5])];
    s.save_routine(b).unwrap();
    assert_eq!(called(&s, 1), began);
    assert_eq!(changed_days(&s, 1), [0u8; 0]);
}

#[test]
fn deleting_a_routine_leaves_no_change_behind_on_the_apps_dates() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[1]);
    s.delete_routine(id_of(&s, "A")).unwrap();
    assert_eq!(changed_days(&s, 1), [0u8; 0]);
}

#[test]
fn warm_up_sets_are_not_hard_work() {
    let mut s = store();
    let mut warm = plan(kg(10, 10));
    warm.set_type = SetType::WarmUp;
    let routines = [("A", "press"), ("B", "squat")]
        .map(|(n, id)| {
            let mut sets = vec![warm.clone(); 2];
            sets.extend(vec![plan(kg(20, 10)); 2]);
            routine(n, vec![item(id, sets)])
        })
        .to_vec();
    let days = vec![Some(0), None, None, None, None, None, Some(1)];
    let week = DATES.map(String::from).to_vec();
    s.use_plan_week("Plan".into(), routines, days, week, DATES[1].into())
        .unwrap();
    // Two working sets: Sunday may take Monday's chest.
    assert_eq!(called(&s, 1), names(["", "", "", "", "", "", "A"]));
}

#[test]
fn a_warm_up_set_is_not_in_the_sets_today_says_were_done() {
    let mut s = store();
    let mut warm = plan(kg(10, 10));
    warm.set_type = SetType::WarmUp;
    let sets = vec![warm, plan(kg(20, 10)), plan(kg(20, 10))];
    let days = vec![Some(0), None, None, None, None, None, None];
    let week = DATES.map(String::from).to_vec();
    s.use_plan_week(
        "Plan".into(),
        vec![routine("A", vec![item("press", sets)])],
        days,
        week,
        DATES[0].into(),
    )
    .unwrap();
    let id = s.routines().unwrap()[0].id;
    done_as(&mut s, id, MONDAY);
    assert_eq!(overview(&s, 0).done[0].sets, 2);
}

const AHEAD: [&str; 7] = [
    "2027-03-01",
    "2027-03-02",
    "2027-03-03",
    "2027-03-04",
    "2027-03-05",
    "2027-03-06",
    "2027-03-07",
];

#[test]
fn the_apps_dates_go_when_the_start_turns_out_to_be_later_than_today() {
    let mut s = store();
    let routines = ["A", "B", "C"]
        .map(|n| routine(n, vec![item("press", vec![plan(kg(20, 10))])]))
        .to_vec();
    let days = vec![Some(0), None, Some(1), None, Some(2), None, None];
    let week = AHEAD.map(String::from).to_vec();
    s.use_plan_week("Plan".into(), routines, days, week, AHEAD[1].into())
        .unwrap();
    let c = id_of(&s, "C");
    s.set_date(AHEAD[5].into(), Some(c)).unwrap();
    // The routine of each day of that week, when it has come.
    let march = |s: &Store| {
        let starts = (100..108).map(|i| MONDAY + i * DAY).collect();
        let days = s
            .week_view(starts, AHEAD.map(String::from).to_vec(), 1)
            .unwrap();
        days.iter().map(|d| d.routine_id).collect::<Vec<_>>()
    };
    let as_begun = march(&s);
    // On the day it was taken, and later, they stay.
    s.forget_dates_ahead(AHEAD[1].into()).unwrap();
    assert_eq!(march(&s), as_begun);

    // Travelling west on the day it was taken puts the start one day ahead: they stay.
    s.forget_dates_ahead(AHEAD[0].into()).unwrap();
    assert_eq!(march(&s), as_begun);

    s.forget_dates_ahead(DATES[1].into()).unwrap();
    let written = s.weeks().unwrap().remove(0).days;
    let mut expected = written.clone();
    // Somebody's own change stays, and Monday is before the start as before.
    expected[5] = Some(c);
    expected[0] = None;
    assert_ne!(as_begun, expected);
    assert_eq!(march(&s), expected);
}

#[test]
fn a_workout_with_every_exercise_taken_out_does_not_tick_the_day_with_a_stretch() {
    let mut s = store();
    let time = Values {
        duration_s: Some(30),
        ..Default::default()
    };
    let mut stretch = item("plank", vec![plan(time)]);
    stretch.section = Section::Stretch;
    let id = s
        .save_routine(routine(
            "A",
            vec![item("press", vec![plan(kg(20, 10))]), stretch.clone()],
        ))
        .unwrap();
    let alone = s.save_routine(routine("B", vec![stretch])).unwrap();
    let w = s.start_workout(Some(id), MONDAY).unwrap();
    let w = s.remove_exercise(w.exercises[0].id).unwrap();
    s.complete_set(w.exercises[0].sets[0].id, MONDAY + 1)
        .unwrap();
    s.finish_workout("A".into(), "".into(), MONDAY + 2, false)
        .unwrap();
    assert_eq!(view(&s, 0)[0].done_workout, None);

    // A routine that only ever had stretches still counts.
    let w = s.start_workout(Some(alone), MONDAY + DAY).unwrap();
    s.complete_set(w.exercises[0].sets[0].id, MONDAY + DAY + 1)
        .unwrap();
    let done = s
        .finish_workout("B".into(), "".into(), MONDAY + DAY + 2, false)
        .unwrap();
    assert_eq!(view(&s, 1)[1].done_workout, Some(done));
}

#[test]
fn the_week_before_the_plan_was_taken_shows_nothing_to_do() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[1]);
    let before = [
        "2026-12-21",
        "2026-12-22",
        "2026-12-23",
        "2026-12-24",
        "2026-12-25",
        "2026-12-26",
        "2026-12-27",
    ]
    .map(String::from)
    .to_vec();
    let starts = (-7..1).map(|i| MONDAY + i * DAY).collect();
    // Looked at with its Tuesday as the day shown, after a workout on it, while it is later now.
    let seen = s
        .week_overview_seen(
            starts,
            before,
            DATES.map(String::from).to_vec(),
            1,
            DATES[1].into(),
        )
        .unwrap();
    assert!(seen.days.iter().all(|d| d.routine_id.is_none()));
}

#[test]
fn a_date_changed_by_hand_goes_back_to_rest_and_not_to_the_apps_workout_once_the_week_is_gone() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[1]);
    let b = id_of(&s, "B");
    // The app put A on this Wednesday; somebody puts B there, then the week goes.
    assert_eq!(called(&s, 1)[2].as_deref(), Some("A"));
    s.set_date(DATES[2].into(), Some(b)).unwrap();
    let id = s.weeks().unwrap()[0].id;
    s.delete_week(id).unwrap();
    s.clear_date(DATES[2].into()).unwrap();
    assert_eq!(view(&s, 1)[2].routine_id, None);
}

#[test]
fn a_start_two_days_ahead_is_a_wrong_date_and_its_dates_go() {
    let mut s = store();
    let routines = ["A", "B", "C"]
        .map(|n| routine(n, vec![item("press", vec![plan(kg(20, 10))])]))
        .to_vec();
    let days = vec![Some(0), None, Some(1), None, Some(2), None, None];
    let week = AHEAD.map(String::from).to_vec();
    s.use_plan_week("Plan".into(), routines, days, week, AHEAD[1].into())
        .unwrap();
    let changes = |s: &Store| {
        let starts = (100..108).map(|i| MONDAY + i * DAY).collect();
        let days = s
            .week_view(starts, AHEAD.map(String::from).to_vec(), 1)
            .unwrap();
        days.iter().map(|d| d.routine_id).collect::<Vec<_>>()
    };
    let as_begun = changes(&s);
    s.forget_dates_ahead("2027-03-01".into()).unwrap();
    assert_eq!(changes(&s), as_begun);
    s.forget_dates_ahead("2027-02-28".into()).unwrap();
    assert_ne!(changes(&s), as_begun);
}

fn in_use(s: &Store) -> Week {
    s.weeks().unwrap().into_iter().find(|w| w.active).unwrap()
}

/// Changes the days of the plan in use, as its page does. Gives what Undo needs.
fn moved(s: &mut Store, from: usize, to: usize, today: &str) -> (Week, Week, Option<Removed>) {
    let before = in_use(s);
    let mut after = before.clone();
    after.days.swap(from, to);
    let removed = s.change_week(after.clone(), today.into()).unwrap();
    (before, after, removed)
}

#[test]
fn undo_of_a_moved_day_gives_the_first_week_its_order_back() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[3]);
    let began = called(&s, 3);
    assert_eq!(began[4].as_deref(), Some("A"));
    let (before, after, removed) = moved(&mut s, 0, 1, DATES[3]);
    assert_ne!(called(&s, 3), began);

    assert!(s
        .undo_week(before.clone(), after, removed, DATES[3].into())
        .unwrap());
    assert_eq!(in_use(&s).days, before.days);
    assert_eq!(called(&s, 3), began);
    assert_eq!(changed_days(&s, 3), [0u8; 0]);
}

#[test]
fn undo_keeps_the_missed_days_offered() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[0]);
    let was = overview(&s, 3);
    assert!(was.days[0].missed, "Monday was not trained");
    let (before, after, removed) = moved(&mut s, 4, 5, DATES[3]);
    assert!(!overview(&s, 3).days[0].missed);

    assert!(s
        .undo_week(before, after, removed, DATES[3].into())
        .unwrap());
    assert_eq!(overview(&s, 3), was);
}

#[test]
fn undo_keeps_what_somebody_changed_on_a_date() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[1]);
    // Wednesday, which the app had filled, is made a rest before the plan is changed.
    s.set_date(DATES[2].into(), None).unwrap();
    let (before, after, removed) = moved(&mut s, 2, 3, DATES[1]);
    s.set_date(DATES[4].into(), None).unwrap();

    assert!(s
        .undo_week(before, after, removed, DATES[1].into())
        .unwrap());
    assert_eq!(called(&s, 1), names(["", "", "", "", "", "", ""]));
    assert_eq!(changed_days(&s, 1), [2, 4]);
    // Taking those back goes to how the week began.
    s.clear_date(DATES[2].into()).unwrap();
    s.clear_date(DATES[4].into()).unwrap();
    assert_eq!(called(&s, 1), names(["", "", "A", "", "B", "", ""]));
}

#[test]
fn undo_leaves_another_change_that_came_in_between() {
    let mut s = store();
    let (_, push, pull) = set_up(&mut s);
    let legs = named(&mut s, "Legs");
    let id = s
        .save_week(week("Mine", &[(0, push)]), DATES[0].into())
        .unwrap();
    s.use_week(id, DATES[0].into()).unwrap();
    let (before, after, removed) = moved(&mut s, 0, 1, DATES[0]);
    // A trainer changes another day meanwhile.
    let mut theirs = after.clone();
    theirs.days[4] = Some(legs);
    s.save_week(theirs, DATES[0].into()).unwrap();
    assert!(s
        .undo_week(before.clone(), after, removed, DATES[0].into())
        .unwrap());
    let days = in_use(&s).days;
    assert_eq!(days, [Some(push), None, None, None, Some(legs), None, None]);

    // Changed again on a day Undo would write: nothing is done.
    let (before, after, removed) = moved(&mut s, 0, 1, DATES[0]);
    let mut theirs = after.clone();
    theirs.days[1] = Some(pull);
    s.save_week(theirs.clone(), DATES[0].into()).unwrap();
    assert!(!s
        .undo_week(before, after, removed, DATES[0].into())
        .unwrap());
    assert_eq!(in_use(&s).days, theirs.days);
}

#[test]
fn undo_of_a_day_whose_workout_is_deleted_does_nothing() {
    let mut s = store();
    take_up(&mut s, THREE, 4, DATES[0]);
    let before = in_use(&s);
    let mut after = before.clone();
    after.days[0] = None;
    let removed = s.change_week(after.clone(), DATES[0].into()).unwrap();
    s.delete_routine(before.days[0].unwrap()).unwrap();
    assert!(!s
        .undo_week(before, after, removed, DATES[0].into())
        .unwrap());
}

#[test]
fn a_plan_that_is_not_in_use_loses_nothing_when_it_changes() {
    let mut s = store();
    let (_, push, _) = set_up(&mut s);
    let id = s
        .save_week(week("Other", &[(0, push)]), DATES[0].into())
        .unwrap();
    let mut other = s.weeks().unwrap().into_iter().find(|w| w.id == id).unwrap();
    other.days.swap(0, 1);
    assert_eq!(s.change_week(other, DATES[0].into()).unwrap(), None);
}

#[test]
fn a_copy_just_added_goes_again_only_if_nothing_was_done_with_it() {
    let mut s = store();
    let add = |s: &mut Store| {
        let id = named(s, "Added");
        s.routines()
            .unwrap()
            .into_iter()
            .find(|r| r.id == id)
            .unwrap()
    };
    let there = |s: &Store, id| s.routines().unwrap().iter().any(|r| r.id == id);

    let untouched = add(&mut s);
    s.drop_unused_routine(untouched.clone()).unwrap();
    assert!(!there(&s, untouched.id));
    // Gone already: nothing to do.
    s.drop_unused_routine(untouched).unwrap();

    let renamed = add(&mut s);
    let mut new_name = renamed.clone();
    new_name.name = "Mine".into();
    s.save_routine(new_name).unwrap();
    s.drop_unused_routine(renamed.clone()).unwrap();
    assert!(there(&s, renamed.id), "it was changed");

    let in_a_plan = add(&mut s);
    s.save_week(week("W", &[(0, in_a_plan.id)]), DATES[0].into())
        .unwrap();
    s.drop_unused_routine(in_a_plan.clone()).unwrap();
    assert!(there(&s, in_a_plan.id), "a plan has it");

    let on_a_date = add(&mut s);
    s.set_date(DATES[3].into(), Some(on_a_date.id)).unwrap();
    s.drop_unused_routine(on_a_date.clone()).unwrap();
    assert!(there(&s, on_a_date.id), "a date has it");

    let trained = add(&mut s);
    s.start_workout(Some(trained.id), MONDAY).unwrap();
    s.drop_unused_routine(trained.clone()).unwrap();
    assert!(there(&s, trained.id), "a workout runs from it");
}
