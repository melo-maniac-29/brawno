//! Personal training: what the client's phone sends and takes in, and the trainer's file. The
//! service is stood in for by answers of its own types.
mod common;
use brawno_api::{coach as api, Person};
use common::*;
use fit_core::{coach_book::Book, *};
use serde_json::{json, Value};

const DAY: i64 = 86_400_000;
/// Monday 28 December 2026, 00:00 UTC.
const MONDAY: i64 = 1_798_416_000_000;
const TODAY: &str = "2026-12-30";
const WEEK_OF: &str = "2026-12-28";
const NOW: i64 = MONDAY + 2 * DAY;

fn mine(relation: &str, history: bool, weight: bool, notes: bool) -> String {
    json!({"trainer": {"relation": relation, "person": {"id": "t", "name": "Rahul"},
        "from_ms": MONDAY, "sharing": {"history": history, "weight": weight, "notes": notes}},
        "invites": []})
    .to_string()
}

/// A store with a trainer since Monday, a week in use (Upper on Monday and Thursday) and a finished
/// workout from before and one from after that day.
fn client() -> (Store, i64) {
    client_in(store())
}

fn client_in(mut s: Store) -> (Store, i64) {
    let upper = upper(&mut s);
    let mut days = vec![None; 7];
    days[0] = Some(upper);
    days[3] = Some(upper);
    let week = s
        .save_week(
            Week {
                id: 0,
                name: "Mine".into(),
                days,
                active: false,
            },
            WEEK_OF.into(),
        )
        .unwrap();
    s.use_week(week, WEEK_OF.into()).unwrap();
    for start in [MONDAY - 10 * DAY, MONDAY + DAY] {
        s.start_workout(Some(upper), start).unwrap();
        finish_all(&mut s, start + 3_600_000);
    }
    s.coach_mine_set("a", &mine("1", false, false, false))
        .unwrap();
    (s, upper)
}

/// Whether a date of this week is one the person, or their trainer, changed.
fn changed(s: &Store) -> bool {
    let dates = (28..=31)
        .map(|d| format!("2026-12-{d}"))
        .chain((1..=3).map(|d| format!("2027-01-0{d}")))
        .collect();
    let starts = (0..=7).map(|d| MONDAY + d * DAY).collect();
    let days = s.week_view(starts, dates, 2).unwrap();
    days.iter().any(|d| d.changed)
}

fn compose(s: &mut Store) -> Option<api::Sync> {
    let body = s.coach_compose("a", TODAY, WEEK_OF, NOW, false).unwrap()?;
    Some(serde_json::from_str(&body).unwrap())
}

fn training(relation: &str, seq: i64, slots: Vec<Value>, lost: Vec<String>) -> String {
    json!({"relation": relation, "seq": seq, "slots": slots, "log": [], "lost": lost, "weights": []}).to_string()
}

/// Sends what waits and has the service take all of it.
fn send(s: &mut Store) -> api::Sync {
    let body = s
        .coach_compose("a", TODAY, WEEK_OF, NOW, false)
        .unwrap()
        .unwrap();
    s.coach_apply(
        "a",
        Some(&body),
        &training("1", 1, vec![], vec![]),
        TODAY,
        NOW,
    )
    .unwrap();
    serde_json::from_str(&body).unwrap()
}

fn slot(key: &str, version: i64, value: Value, was: Value) -> Value {
    json!({"key": key, "version": version, "author": "trainer", "at": 5, "value": value,
        "as_week": false, "was": was, "was_as_week": false, "asked": false})
}

/// A week of the trainer's, as a plan file: `days` of routines given as (name, exercise ids).
fn week_value(title: &str, days: &[Option<(&str, &str)>]) -> Value {
    let mut routines: Vec<Value> = Vec::new();
    let mut week = Vec::new();
    for day in days {
        week.push(day.map(|(name, id)| {
            let routine = json!({"name": name, "exercises": [{"id": id, "sets": [{"count": 3, "reps": [10, 10], "rest": 90}]}]});
            match routines.iter().position(|r| *r == routine) {
                Some(i) => i,
                None => {
                    routines.push(routine);
                    routines.len() - 1
                }
            }
        }));
    }
    let count = week.iter().flatten().count();
    json!({"format": 1, "title": title, "place": "gym", "days": count, "week": week, "routines": routines})
}

fn active(s: &Store) -> Week {
    s.weeks().unwrap().into_iter().find(|w| w.active).unwrap()
}

fn names(s: &Store) -> Vec<Option<String>> {
    let routines = s.routines().unwrap();
    active(s)
        .days
        .iter()
        .map(|d| d.map(|id| routines.iter().find(|r| r.id == id).unwrap().name.clone()))
        .collect()
}

#[test]
fn nothing_is_composed_without_a_trainer_or_for_another_account() {
    let (mut s, _) = client();
    assert!(s
        .coach_compose("b", TODAY, WEEK_OF, NOW, false)
        .unwrap()
        .is_none());
    s.coach_reset().unwrap();
    assert!(compose(&mut s).is_none());
}

#[test]
fn the_week_and_workouts_since_the_first_day_are_sent_once() {
    let (mut s, _) = client();
    let sent = send(&mut s);
    assert_eq!(sent.changes.len(), 1);
    assert_eq!(sent.changes[0].key, "week");
    let week: fit_plan::Plan =
        serde_json::from_str(sent.changes[0].value.as_ref().unwrap().get()).unwrap();
    assert_eq!(
        week.week,
        Some(vec![Some(0), None, None, Some(0), None, None, None])
    );
    assert_eq!(sent.workouts.len(), 1);
    assert_eq!(sent.workouts[0].started_ms, MONDAY + DAY);
    assert_eq!(sent.workouts[0].exercises[0].sets.len(), 3);
    assert!(compose(&mut s).is_none(), "nothing is sent twice");
}

#[test]
fn a_change_sent_again_keeps_its_id_until_it_changes() {
    let (mut s, upper) = client();
    let first = compose(&mut s).unwrap().changes.remove(0);
    // The answer was lost.
    assert_eq!(compose(&mut s).unwrap().changes[0].id, first.id);
    let mut week = active(&s);
    week.days[1] = Some(upper);
    s.save_week(week, TODAY.into()).unwrap();
    assert_ne!(compose(&mut s).unwrap().changes[0].id, first.id);
}

#[test]
fn earlier_workouts_notes_and_weight_go_only_while_shared() {
    let (mut s, _) = client();
    s.add_body_weight(70_000, MONDAY).unwrap();
    let sent = send(&mut s);
    assert!(sent.weights.is_empty() && sent.workouts.len() == 1);
    s.coach_mine_set("a", &mine("1", true, true, false))
        .unwrap();
    let sent = send(&mut s);
    assert_eq!(sent.workouts.len(), 1);
    assert_eq!(sent.workouts[0].started_ms, MONDAY - 10 * DAY);
    assert_eq!(sent.weights.len(), 1);
    assert!(compose(&mut s).is_none());
    // Off and on again: the service has deleted them.
    s.coach_mine_set("a", &mine("1", false, false, false))
        .unwrap();
    assert!(compose(&mut s).is_none());
    s.coach_mine_set("a", &mine("1", true, true, false))
        .unwrap();
    let sent = compose(&mut s).unwrap();
    assert_eq!((sent.workouts.len(), sent.weights.len()), (1, 1));
}

#[test]
fn a_body_weight_is_sent_once() {
    let (mut s, _) = client();
    s.coach_mine_set("a", &mine("1", false, true, false))
        .unwrap();
    s.add_body_weight(70_000, MONDAY).unwrap();
    assert_eq!(send(&mut s).weights.len(), 1);
    s.add_body_weight(71_000, MONDAY + DAY).unwrap();
    let next = send(&mut s);
    assert_eq!(next.relation, "1");
    assert_eq!(
        next.weights.iter().map(|w| w.grams).collect::<Vec<_>>(),
        [71_000],
        "each counts towards the day's limit"
    );
    assert!(compose(&mut s).is_none());
}

#[test]
fn a_trainers_plan_leaves_the_persons_own_notes() {
    let (mut s, upper) = client();
    let mut routine = s
        .routines()
        .unwrap()
        .into_iter()
        .find(|r| r.id == upper)
        .unwrap();
    routine.exercises[0].notes = "seat on 4".into();
    s.save_routine(routine).unwrap();
    send(&mut s);
    let mut after = compose_week(&s);
    let first = after["routines"][0]["exercises"][0]
        .as_object_mut()
        .unwrap();
    first.remove("notes");
    first.insert(
        "sets".into(),
        json!([{"count": 4, "reps": [6, 6], "rest": 120}]),
    );
    let give = |s: &mut Store, version, after: &Value| {
        let slots = vec![slot("week", version, after.clone(), Value::Null)];
        s.coach_apply(
            "a",
            None,
            &training("1", version, slots, vec![]),
            TODAY,
            NOW,
        )
        .unwrap();
        let id = active(s).days[0].unwrap();
        let found = s.routines().unwrap().into_iter().find(|r| r.id == id);
        found.unwrap().exercises[0].notes.clone()
    };
    // The trainer is not shown notes, so their plan has none.
    assert_eq!(give(&mut s, 2, &after), "seat on 4");
    after["routines"][0]["exercises"][0]["notes"] = json!("elbows in");
    assert_eq!(give(&mut s, 3, &after), "seat on 4\nelbows in");
    after["routines"][0]["exercises"][0]["sets"] =
        json!([{"count": 2, "reps": [6, 6], "rest": 120}]);
    assert_eq!(give(&mut s, 4, &after), "seat on 4\nelbows in", "once");
    after["routines"][0]["exercises"][0]["notes"] = json!("slower");
    assert_eq!(
        give(&mut s, 5, &after),
        "seat on 4\nslower",
        "in place of the trainer's last"
    );
}

#[test]
fn a_deleted_workout_is_taken_back() {
    let (mut s, _) = client();
    let sent = send(&mut s);
    let id = s.workouts(None, 1).unwrap()[0].id;
    s.delete_workout(id).unwrap();
    let next = send(&mut s);
    assert_eq!(next.removed.len(), 1);
    assert_eq!(next.removed[0].uid, sent.workouts[0].uid);
    assert!(compose(&mut s).is_none());
}

#[test]
fn a_new_relation_starts_from_nothing() {
    let (mut s, _) = client();
    send(&mut s);
    s.coach_mine_set("a", &mine("2", false, false, false))
        .unwrap();
    let again = compose(&mut s).unwrap();
    assert_eq!(
        (again.since, again.changes.len(), again.workouts.len()),
        (0, 1, 1)
    );
    // An answer of the relation before is left alone.
    let old = training(
        "1",
        9,
        vec![slot(
            "week",
            9,
            week_value(
                "Theirs",
                &[Some(("Legs", "squat")), None, None, None, None, None, None],
            ),
            Value::Null,
        )],
        vec![],
    );
    assert!(!s.coach_apply("a", None, &old, TODAY, NOW).unwrap());
    assert!(!s
        .coach_apply("b", None, &old.replace("\"1\"", "\"2\""), TODAY, NOW)
        .unwrap());
    assert_eq!(active(&s).name, "Mine");
    assert_eq!(s.coach_mine("a").unwrap().unwrap().seq, 0);
}

#[test]
fn a_week_of_another_name_replaces_the_week_and_keeps_the_old_one() {
    let (mut s, upper) = client();
    send(&mut s);
    s.set_date("2027-01-02".into(), Some(upper)).unwrap();
    send(&mut s);
    let legs = Some(("Legs", "squat"));
    let given = week_value("Theirs", &[None, legs, None, None, legs, None, None]);
    let answer = training("1", 5, vec![slot("week", 5, given, Value::Null)], vec![]);
    assert!(s.coach_apply("a", None, &answer, TODAY, NOW).unwrap());
    assert_eq!(active(&s).name, "Theirs");
    assert_eq!(s.weeks().unwrap().len(), 2);
    assert!(!changed(&s), "as Use this week does");
    // The dropped date is told; the trainer's week is not sent back.
    let next = compose(&mut s).unwrap();
    assert_eq!(next.changes.len(), 1);
    assert_eq!(
        (next.changes[0].key.as_str(), next.changes[0].as_week),
        ("date:2027-01-02", true)
    );
}

#[test]
fn a_changed_week_keeps_the_weights_and_shows_old_beside_new() {
    let (mut s, upper) = client();
    send(&mut s);
    let before = compose_week(&s);
    let mut after = before.clone();
    after["week"] = json!([0, null, null, 1, null, null, null]);
    after["routines"]
        .as_array_mut()
        .unwrap()
        .push(json!({"name": "Legs",
        "exercises": [{"id": "squat", "sets": [{"count": 3, "reps": [5, 5], "rest": 90}]}]}));
    let answer = training(
        "1",
        2,
        vec![slot("week", 2, after.clone(), before.clone())],
        vec![],
    );
    assert!(s.coach_apply("a", None, &answer, TODAY, NOW).unwrap());
    assert_eq!(active(&s).name, "Mine");
    assert_eq!(s.weeks().unwrap().len(), 1);
    // The routine that did not change is the same one, weights and all.
    assert_eq!(active(&s).days[0], Some(upper));
    assert_eq!(names(&s)[3].as_deref(), Some("Legs"));
    assert!(
        compose(&mut s).is_none(),
        "the trainer's change does not come back"
    );

    let changes = s.coach_changes("a", TODAY).unwrap();
    assert_eq!(changes.len(), 1);
    assert_eq!(
        changes[0].days,
        vec![CoachDay {
            day: 3,
            date: None,
            old: Some("Upper".into()),
            new: Some("Legs".into())
        }]
    );
    assert!(!changes[0].seen && !changes[0].asked);
    s.coach_seen("week", 2).unwrap();
    assert!(!s.coach_ask("week", true, 1).unwrap(), "an older change");
    assert!(s.coach_ask("week", true, 2).unwrap());
    let changes = s.coach_changes("a", TODAY).unwrap();
    assert!(changes[0].seen && changes[0].asked);
    let sent = send(&mut s);
    assert_eq!(
        (sent.asks.len(), sent.asks[0].ask, sent.asks[0].version),
        (1, true, 2)
    );
    assert!(compose(&mut s).is_none());

    // The same value again, only to say that it is asked: what the person did since stays.
    let mut week = active(&s);
    week.days[5] = Some(upper);
    s.save_week(week, TODAY.into()).unwrap();
    let mut asked = slot("week", 3, after, before);
    asked["asked"] = json!(true);
    s.coach_apply(
        "a",
        None,
        &training("1", 3, vec![asked], vec![]),
        TODAY,
        NOW,
    )
    .unwrap();
    assert!(active(&s).days[5].is_some());
}

fn compose_week(s: &Store) -> Value {
    let plan = Plan {
        title: "Mine".into(),
        about: String::new(),
        author: String::new(),
        place: Place::Gym,
        days: 2,
        week: vec![Some(0), None, None, Some(0), None, None, None],
        routines: vec![s.routines().unwrap()[0].clone()],
    };
    serde_json::from_str(&s.write_plan(plan).unwrap()).unwrap()
}

#[test]
fn a_changed_routine_takes_over_the_weights_it_had() {
    let (mut s, _) = client();
    send(&mut s);
    let before = compose_week(&s);
    let mut after = before.clone();
    after["routines"][0]["exercises"][0]["sets"] =
        json!([{"count": 4, "reps": [6, 6], "rest": 120}]);
    let answer = training("1", 2, vec![slot("week", 2, after, before)], vec![]);
    s.coach_apply("a", None, &answer, TODAY, NOW).unwrap();
    let id = active(&s).days[0].unwrap();
    let new = s
        .routines()
        .unwrap()
        .into_iter()
        .find(|r| r.id == id)
        .unwrap();
    assert_eq!(new.exercises[0].sets.len(), 4);
    assert_eq!(new.exercises[0].sets[3].target.weight_grams, Some(20_000));
    assert_eq!(new.exercises[1].sets[0].target.weight_grams, Some(40_000));
}

#[test]
fn a_change_overtaken_by_the_trainer_gives_way() {
    let (mut s, upper) = client();
    send(&mut s);
    let mut week = active(&s);
    week.days[1] = Some(upper);
    s.save_week(week, TODAY.into()).unwrap();
    let body = s
        .coach_compose("a", TODAY, WEEK_OF, NOW, false)
        .unwrap()
        .unwrap();
    let sent: api::Sync = serde_json::from_str(&body).unwrap();
    let theirs = week_value(
        "Mine",
        &[None, None, Some(("Legs", "squat")), None, None, None, None],
    );
    let answer = training(
        "1",
        4,
        vec![slot("week", 4, theirs, Value::Null)],
        vec![sent.changes[0].id.clone()],
    );
    s.coach_apply("a", Some(&body), &answer, TODAY, NOW)
        .unwrap();
    assert_eq!(names(&s)[2].as_deref(), Some("Legs"));
    assert_eq!(names(&s)[1], None);
    assert!(compose(&mut s).is_none());
}

#[test]
fn a_date_of_the_trainers_is_set_and_taken_back() {
    let (mut s, _) = client();
    send(&mut s);
    let one = json!({"format": 1, "title": "Legs", "place": "gym", "days": 1, "routines":
        [{"name": "Legs", "exercises": [{"id": "squat", "sets": [{"reps": [5, 5], "rest": 90}]}]}]});
    let mut given = slot("date:2027-01-01", 2, one, Value::Null);
    given["was_as_week"] = json!(true);
    s.coach_apply(
        "a",
        None,
        &training("1", 2, vec![given], vec![]),
        TODAY,
        NOW,
    )
    .unwrap();
    assert!(changed(&s));
    let changes = s.coach_changes("a", TODAY).unwrap();
    assert_eq!(
        changes[0].days,
        vec![CoachDay {
            day: 4,
            date: Some("2027-01-01".into()),
            old: None,
            new: Some("Legs".into())
        }]
    );
    assert!(compose(&mut s).is_none());
    // The day has passed: it is no longer news.
    assert!(s.coach_changes("a", "2027-01-02").unwrap().is_empty());
    let mut back = slot("date:2027-01-01", 3, Value::Null, Value::Null);
    back["as_week"] = json!(true);
    back["was_as_week"] = json!(true);
    s.coach_apply("a", None, &training("1", 3, vec![back], vec![]), TODAY, NOW)
        .unwrap();
    assert!(!changed(&s));
    assert!(s.coach_changes("a", TODAY).unwrap().is_empty());
}

fn page(clients: &[(&str, &str)]) -> String {
    serde_json::to_string(&api::Clients {
        items: clients
            .iter()
            .map(|(relation, name)| api::Client {
                relation: (*relation).into(),
                person: Person {
                    id: format!("id-{name}"),
                    handle: None,
                    name: (*name).into(),
                    avatar: String::new(),
                    may_name: false,
                    week: None,
                },
                from_ms: MONDAY,
                sharing: api::Sharing::default(),
                summary: api::Summary::default(),
            })
            .collect(),
        next: None,
        active: clients.len() as i64,
    })
    .unwrap()
}

/// The trainer's file with what the client of [`client`] would have sent.
fn book(folder: &std::path::Path) -> Book {
    let (mut s, _) = client();
    let sent = compose(&mut s).unwrap();
    let mut book = Book::open(folder.join("clients.db").to_str().unwrap()).unwrap();
    book.save_clients("t", &[page(&[("1", "Anu")])]).unwrap();
    let week: Value = serde_json::from_str(sent.changes[0].value.as_ref().unwrap().get()).unwrap();
    let mut held = slot("week", 1, week, Value::Null);
    held["author"] = json!("client");
    book.apply_training("t", "1", None, &training("1", 1, vec![held], vec![]))
        .unwrap();
    let workout = &sent.workouts[0];
    let log = json!({"relation": "1", "after": 1, "more": false, "items":
        [{"uid": workout.uid, "workout": serde_json::to_value(workout).unwrap()}]});
    book.apply_log("t", "1", &log.to_string()).unwrap();
    book
}

/// What the view's week says, Monday first.
fn view_names(book: &Book, own: &Store) -> Vec<Option<String>> {
    names(&book.view(own, "t", "1").unwrap())
}

#[test]
fn a_clients_training_is_seen_through_a_store_of_its_own() {
    let folder = tempfile::tempdir().unwrap();
    let book = book(folder.path());
    let mut own = store();
    let view = book.view(&own, "t", "1").unwrap();
    assert_eq!(view.workouts(None, 10).unwrap().len(), 1);
    assert!(!view.exercise_records("press").unwrap().is_empty());
    assert_eq!(view.exercise_history("press", None, 10).unwrap().len(), 1);
    assert_eq!(view_names(&book, &own)[0].as_deref(), Some("Upper"));
    // Nothing of it is the trainer's.
    assert!(own.workouts(None, 10).unwrap().is_empty());
    assert!(own.routines().unwrap().is_empty());
    assert!(own.weeks().unwrap().is_empty());
    let backup = own.write_backup(1).unwrap();
    assert!(!backup.contains("Upper") && !backup.contains("Anu"));
    // Another account on this phone sees nothing.
    assert!(book.view(&own, "x", "1").is_err());
    assert!(book.clients("x").unwrap().is_empty());
    own.save_routine(routine("x", vec![])).unwrap();
}

#[test]
fn a_trainers_changes_wait_and_show_at_once() {
    let folder = tempfile::tempdir().unwrap();
    let mut book = book(folder.path());
    let mut own = store();
    let legs = routine("Legs", vec![item("squat", vec![plan(kg(60, 5))])]);
    book.set_day(&own, "t", "1", 1, Some(legs), TODAY).unwrap();
    book.swap(&own, "t", "1", 0, 2, TODAY).unwrap();
    let names = view_names(&book, &own);
    assert_eq!(
        names[..4],
        [
            None,
            Some("Legs".into()),
            Some("Upper".into()),
            Some("Upper".into())
        ]
    );
    assert_eq!(book.clients("t").unwrap()[0].waiting, 1);
    assert_eq!(book.waiting("t", "1", TODAY).unwrap().waiting, ["week"]);
    let body = book.compose("t", "1").unwrap().unwrap();
    let sent: api::PlanChanges = serde_json::from_str(&body).unwrap();
    assert_eq!((sent.changes.len(), sent.changes[0].base), (1, 1));
    assert_eq!(sent.relation, "1");
    assert!(
        !sent.changes[0]
            .value
            .as_ref()
            .unwrap()
            .get()
            .contains("60000"),
        "no weights in a plan"
    );

    let view = book.view(&own, "t", "1").unwrap();
    let mut upper = view
        .routines()
        .unwrap()
        .into_iter()
        .find(|r| r.name == "Upper")
        .unwrap();
    upper.exercises.truncate(1);
    book.save_routine(&own, "t", "1", upper).unwrap();
    let after = book.view(&own, "t", "1").unwrap();
    let id = active(&after).days[2].unwrap();
    assert_eq!(
        after
            .routines()
            .unwrap()
            .iter()
            .find(|r| r.id == id)
            .unwrap()
            .exercises
            .len(),
        1
    );
    assert_eq!(active(&after).days[3], Some(id), "every day that has it");

    // An answer to another relation changes nothing; the right one clears what was sent.
    let newer = book.compose("t", "1").unwrap().unwrap();
    book.apply_training("t", "1", Some(&newer), &training("2", 3, vec![], vec![]))
        .unwrap();
    assert_eq!(book.clients("t").unwrap()[0].waiting, 1);
    book.apply_training("t", "1", Some(&newer), &training("1", 3, vec![], vec![]))
        .unwrap();
    assert_eq!(book.clients("t").unwrap()[0].waiting, 0);
    assert!(book.compose("t", "1").unwrap().is_none());
    own.save_routine(routine("x", vec![])).unwrap();
}

#[test]
fn a_week_is_given_and_an_ask_answered() {
    let folder = tempfile::tempdir().unwrap();
    let mut book = book(folder.path());
    let own = store();
    let core = routine("Core", vec![item("plank", vec![])]);
    let mut core = core;
    core.exercises[0].sets = vec![plan(Values {
        duration_s: Some(30),
        ..Default::default()
    })];
    let unused = routine("Unused", vec![item("squat", vec![plan(kg(1, 1))])]);
    let given = Plan {
        title: "Theirs".into(),
        about: "words".into(),
        author: String::new(),
        place: Place::Gym,
        days: 1,
        week: vec![None, None, Some(1), None, None, None, None],
        routines: vec![unused, core],
    };
    book.give(&own, "t", "1", given).unwrap();
    assert_eq!(view_names(&book, &own)[2].as_deref(), Some("Core"));
    let body = book.compose("t", "1").unwrap().unwrap();
    assert!(!body.contains("Unused"));
    book.apply_training("t", "1", Some(&body), &training("1", 2, vec![], vec![]))
        .unwrap();

    let mut held = slot(
        "week",
        3,
        week_value(
            "Theirs",
            &[Some(("Legs", "squat")), None, None, None, None, None, None],
        ),
        week_value(
            "Mine",
            &[None, Some(("Upper", "press")), None, None, None, None, None],
        ),
    );
    held["asked"] = json!(true);
    book.apply_training("t", "1", None, &training("1", 3, vec![held], vec![]))
        .unwrap();
    // What is asked for back, day by day: what was there and what is there now.
    let waiting = book.waiting("t", "1", TODAY).unwrap();
    assert_eq!(waiting.asked, ["week"]);
    let asks = waiting.asks;
    assert_eq!(
        (asks.len(), asks[0].key.as_str(), asks[0].version),
        (1, "week", 3)
    );
    let days: Vec<_> = asks[0]
        .days
        .iter()
        .map(|d| (d.day, d.old.as_deref(), d.new.as_deref()))
        .collect();
    assert_eq!(days, [(0, None, Some("Legs")), (1, Some("Upper"), None)]);
    book.answer("t", "1", "week", true).unwrap();
    assert_eq!(view_names(&book, &own)[1].as_deref(), Some("Upper"));
    assert!(book.waiting("t", "1", TODAY).unwrap().asked.is_empty());
    book.answer("t", "1", "week", false).unwrap();
    assert_eq!(view_names(&book, &own)[0].as_deref(), Some("Legs"));
    // The card was from before: the ask is gone, so nothing is given back.
    let listed = page(&[("1", "Anu")]).replace("\"asks\":0", "\"asks\":129");
    book.save_clients("t", &[listed]).unwrap();
    assert_eq!(book.clients("t").unwrap()[0].asks, 129, "as the list says");
    let now = slot(
        "week",
        5,
        week_value(
            "Theirs",
            &[None, None, Some(("Arms", "press")), None, None, None, None],
        ),
        Value::Null,
    );
    book.apply_training("t", "1", None, &training("1", 5, vec![now], vec![]))
        .unwrap();
    let refused = book.answer("t", "1", "week", true).unwrap_err();
    assert!(refused
        .to_string()
        .starts_with("The plan has changed since"));
    assert_eq!(
        book.clients("t").unwrap()[0].asks,
        0,
        "what was read is newer than the list"
    );
}

#[test]
fn a_new_week_is_said_once_even_with_nothing_to_send() {
    let (mut s, _) = client();
    send(&mut s);
    assert!(compose(&mut s).is_none());
    let body = s
        .coach_compose("a", TODAY, WEEK_OF, NOW, true)
        .unwrap()
        .unwrap();
    let sent: api::Sync = serde_json::from_str(&body).unwrap();
    assert_eq!(sent.week_of, WEEK_OF);
    assert!(sent.changes.is_empty() && sent.workouts.is_empty());
}

#[test]
fn body_weight_from_before_the_first_day_is_not_shared_and_is_taken_back() {
    let (mut s, _) = client();
    s.add_body_weight(70_000, MONDAY - 30 * DAY).unwrap();
    s.add_body_weight(71_000, MONDAY + DAY).unwrap();
    s.coach_mine_set("a", &mine("1", false, true, false))
        .unwrap();
    let sent = send(&mut s);
    assert_eq!(
        sent.weights.iter().map(|w| w.grams).collect::<Vec<_>>(),
        [71_000]
    );
    // As an app from before this sent it.
    let before = mine("1", false, true, false).replace(&MONDAY.to_string(), "0");
    s.coach_mine_set("a", &before).unwrap();
    assert_eq!(send(&mut s).weights.len(), 1);
    s.coach_mine_set("a", &mine("1", false, true, false))
        .unwrap();
    let next = send(&mut s);
    assert_eq!(next.unweighed, [MONDAY - 30 * DAY]);
    assert!(next.weights.is_empty() && compose(&mut s).is_none());
}

#[test]
fn whoever_is_gone_is_erased() {
    let folder = tempfile::tempdir().unwrap();
    let mut book = book(folder.path());
    let own = store();
    // Not the whole list: nothing is judged by it.
    let partial = page(&[]).replace("\"next\":null", "\"next\":\"5\"");
    assert!(book.save_clients("t", &[partial]).is_err());
    assert_eq!(book.clients("t").unwrap().len(), 1);
    book.set_day(&own, "t", "1", 1, None, TODAY).unwrap();
    book.save_clients("t", &[page(&[])]).unwrap();
    assert!(book.clients("t").unwrap().is_empty());
    // Coaching the same person again starts from nothing.
    book.save_clients("t", &[page(&[("2", "Anu")])]).unwrap();
    assert!(book
        .view(&own, "t", "2")
        .unwrap()
        .workouts(None, 10)
        .unwrap()
        .is_empty());
    book.save_clients("u", &[page(&[])]).unwrap();
    assert!(book.clients("t").unwrap().is_empty(), "another account");
}

#[test]
fn a_trainers_own_exercise_goes_into_a_clients_routine() {
    let folder = tempfile::tempdir().unwrap();
    let mut book = book(folder.path());
    let mut own = store();
    let sled = own
        .create_exercise(NewExercise {
            name: "Sled push".into(),
            kind: Kind::WeightReps,
            muscle: "Quads".into(),
            clip_id: None,
        })
        .unwrap();
    let mut routine = book.view(&own, "t", "1").unwrap().routines().unwrap()[0].clone();
    routine
        .exercises
        .push(item(&sled.id, vec![plan(kg(60, 5))]));
    book.save_routine(&own, "t", "1", routine).unwrap();
    let body = book.compose("t", "1").unwrap().unwrap();
    assert!(body.contains("Sled push"));
}

#[test]
fn a_week_made_all_rest_stays_the_week() {
    let (mut s, _) = client();
    send(&mut s);
    let name = active(&s).name;
    let gone = slot("week", 2, Value::Null, compose_week(&s));
    assert!(s
        .coach_apply("a", None, &training("1", 2, vec![gone], vec![]), TODAY, NOW)
        .unwrap());
    assert_eq!(active(&s).name, name);
    assert!(active(&s).days.iter().all(Option::is_none));
    assert!(compose(&mut s).is_none(), "and nothing goes back");
}

fn part(section: Section, id: &str, weight: i64) -> RoutineExercise {
    RoutineExercise {
        section,
        ..item(id, vec![plan(kg(weight, 10))])
    }
}

/// A warm-up and a working set of the same move, then a stretch, on Monday and Thursday.
fn with_parts() -> (Store, i64) {
    let (mut s, upper) = client();
    let mut routine = s.routines().unwrap().remove(0);
    routine.exercises = vec![
        part(Section::WarmUp, "press", 5),
        part(Section::Workout, "press", 20),
        part(Section::Stretch, "row", 1),
    ];
    s.save_routine(routine).unwrap();
    (s, upper)
}

/// Does the first set of the running workout only, the warm-up, and finishes.
fn only_the_warm_up(s: &mut Store, routine: i64, at: i64) {
    let workout = s.start_workout(Some(routine), at).unwrap();
    s.complete_set(workout.exercises[0].sets[0].id, at + 1)
        .unwrap();
    s.finish_workout("Upper".into(), "".into(), at + 2, false)
        .unwrap();
}

#[test]
fn warm_up_and_stretch_stay_what_they_are_for_the_trainer() {
    let (mut s, upper) = with_parts();
    only_the_warm_up(&mut s, upper, MONDAY + 2 * DAY);
    let body = s
        .coach_compose("a", TODAY, WEEK_OF, NOW, false)
        .unwrap()
        .unwrap();
    let wire: Value = serde_json::from_str(&body).unwrap();
    let week = &wire["changes"][0]["value"]["routines"][0]["exercises"];
    assert_eq!(week[0]["part"], "warm-up");
    assert_eq!(week[2]["part"], "stretch");
    // The newest first: the warm-up alone, with the workout's row left empty.
    let alone = &wire["workouts"][0]["exercises"];
    assert_eq!(alone[0]["part"], "warm-up");
    assert_eq!(alone[1]["sets"], json!([]));

    let sent: api::Sync = serde_json::from_str(&body).unwrap();
    let folder = tempfile::tempdir().unwrap();
    let mut book = Book::open(folder.path().join("c.db").to_str().unwrap()).unwrap();
    book.save_clients("t", &[page(&[("1", "Anu")])]).unwrap();
    let items: Vec<Value> = sent
        .workouts
        .iter()
        .take(1)
        .map(|w| json!({"uid": w.uid, "workout": serde_json::to_value(w).unwrap()}))
        .collect();
    let log = json!({"relation": "1", "after": 1, "more": false, "items": items});
    book.apply_log("t", "1", &log.to_string()).unwrap();
    let view = book.view(&store(), "t", "1").unwrap();
    let held = view.workout(view.workouts(None, 1).unwrap()[0].id).unwrap();
    assert_eq!(held.exercises[0].section, Section::WarmUp);
    assert_eq!(held.exercises.len(), 1, "the empty row is not shown");
    let days = [0, 1, 2, 3, 4, 5, 6, 7].map(|d| MONDAY + d * DAY);
    let dates: Vec<String> = (28..=31)
        .map(|d| format!("2026-12-{d}"))
        .chain((1..=3).map(|d| format!("2027-01-0{d}")))
        .collect();
    let seen = view
        .week_view(days[..].to_vec(), dates[..7].to_vec(), 2)
        .unwrap();
    assert!(seen[2].done_workout.is_none(), "a warm-up is not training");
}

#[test]
fn a_trainers_plan_takes_weights_and_notes_from_the_same_part() {
    let (mut s, _) = with_parts();
    send(&mut s);
    let mut after = compose_week(&s);
    after["routines"][0]["exercises"][1]["sets"] =
        json!([{"count": 4, "reps": [6, 6], "rest": 120}]);
    let answer = training("1", 2, vec![slot("week", 2, after, Value::Null)], vec![]);
    s.coach_apply("a", None, &answer, TODAY, NOW).unwrap();
    let id = active(&s).days[0].unwrap();
    let new = s
        .routines()
        .unwrap()
        .into_iter()
        .find(|r| r.id == id)
        .unwrap();
    let weights: Vec<_> = new
        .exercises
        .iter()
        .map(|e| (e.section, e.sets[0].target.weight_grams))
        .collect();
    assert_eq!(
        weights,
        [
            (Section::WarmUp, Some(5_000)),
            (Section::Workout, Some(20_000)),
            (Section::Stretch, Some(1_000))
        ]
    );
}

#[test]
fn a_changed_start_is_the_same_workout_changed() {
    let (mut s, _) = client();
    let first = send(&mut s).workouts.remove(0);
    let id = s.workouts(None, 1).unwrap()[0].id;
    let mut workout = s.workout(id).unwrap();
    workout.started_ms -= 3 * DAY / 2;
    s.edit_workout(workout.clone()).unwrap();
    let next = compose(&mut s).unwrap();
    assert!(next.removed.is_empty(), "it was not removed");
    assert_eq!(next.workouts.len(), 1);
    assert_eq!(next.workouts[0].uid, first.uid);
    assert_eq!(next.workouts[0].started_ms, workout.started_ms);
    assert_ne!(next.workouts[0].date, first.date, "its day moved with it");
    assert!(next.sent_ms > 0);
}

#[test]
fn a_workout_the_service_would_not_take_stays_until_it_would() {
    let (mut s, upper) = client();
    send(&mut s);
    // More sets than one workout may send, and one of a day to come by the phone's own clock.
    let long = s
        .start_workout(Some(upper), MONDAY + DAY + 7_200_000)
        .unwrap();
    for _ in 0..200 {
        s.add_set(long.exercises[0].id).unwrap();
    }
    finish_all(&mut s, MONDAY + DAY + 9_000_000);
    s.start_workout(Some(upper), NOW + 3 * DAY).unwrap();
    finish_all(&mut s, NOW + 3 * DAY + 3_600_000);
    s.start_workout(Some(upper), MONDAY + 3_600_000).unwrap();
    finish_all(&mut s, MONDAY + 7_200_000);
    let sent = send(&mut s);
    assert_eq!(
        sent.workouts
            .iter()
            .map(|w| w.started_ms)
            .collect::<Vec<_>>(),
        [MONDAY + 3_600_000]
    );
    assert!(sent.removed.is_empty());
    assert!(
        compose(&mut s).is_none(),
        "nothing is tried again and again"
    );
    // The day has come.
    let body = s
        .coach_compose("a", TODAY, WEEK_OF, NOW + 3 * DAY, false)
        .unwrap()
        .unwrap();
    let later: api::Sync = serde_json::from_str(&body).unwrap();
    assert_eq!(
        later
            .workouts
            .iter()
            .map(|w| w.started_ms)
            .collect::<Vec<_>>(),
        [NOW + 3 * DAY]
    );
}

#[test]
fn a_plan_with_an_exercise_this_version_lacks_waits_for_an_update_and_the_rest_goes_on() {
    let (mut s, upper) = client();
    send(&mut s);
    let before = names(&s);
    let lacking = week_value(
        "Next",
        &[
            Some(("Legs", "from-a-newer-app")),
            None,
            None,
            None,
            None,
            None,
            None,
        ],
    );
    let date = json!({"format": 1, "title": "Legs", "place": "gym", "days": 1, "routines":
        [{"name": "Legs", "exercises": [{"id": "squat", "sets": [{"count": 3, "reps": [8, 8], "rest": 90}]}]}]});
    let answer = training(
        "1",
        7,
        vec![
            slot("week", 6, lacking.clone(), Value::Null),
            slot("date:2026-12-31", 7, date, Value::Null),
        ],
        vec![],
    );
    assert!(
        s.coach_apply("a", None, &answer, TODAY, NOW).unwrap(),
        "the date is taken"
    );
    assert_eq!(names(&s), before, "the week stays");
    let mine = s.coach_mine("a").unwrap().unwrap();
    assert!(mine.update);
    assert_eq!(mine.seq, 1, "asked for again, for after the update");
    // What the person changes in the meantime must not go over the plan they have not seen.
    let mut week = active(&s);
    week.days[1] = Some(upper);
    s.save_week(week, TODAY.into()).unwrap();
    assert!(compose(&mut s).is_none_or(|c| c.changes.iter().all(|c| c.key != "week")));
    // The app now knows the exercise.
    let known = week_value(
        "Next",
        &[Some(("Legs", "squat")), None, None, None, None, None, None],
    );
    let answer = training("1", 7, vec![slot("week", 6, known, Value::Null)], vec![]);
    s.coach_apply("a", None, &answer, TODAY, NOW).unwrap();
    assert_eq!(active(&s).name, "Next");
    let mine = s.coach_mine("a").unwrap().unwrap();
    assert!(!mine.update);
    assert_eq!(mine.seq, 7);
}

#[test]
fn a_deleted_body_weight_is_taken_from_the_trainer_too() {
    let (mut s, _) = client();
    s.coach_mine_set("a", &mine("1", false, true, false))
        .unwrap();
    let id = s.add_body_weight(70_000, MONDAY).unwrap();
    send(&mut s);
    s.delete_body_weight(id).unwrap();
    let next = send(&mut s);
    assert_eq!(next.unweighed, [MONDAY]);
    assert!(compose(&mut s).is_none());
}

#[test]
fn a_routine_the_trainer_renamed_keeps_the_persons_notes_and_weights() {
    let (mut s, upper) = client();
    let mut routine = s
        .routines()
        .unwrap()
        .into_iter()
        .find(|r| r.id == upper)
        .unwrap();
    routine.exercises[0].notes = "seat on 4".into();
    s.save_routine(routine).unwrap();
    send(&mut s);
    let mut renamed = compose_week(&s);
    renamed["routines"][0]["name"] = json!("Push day");
    let answer = training("1", 2, vec![slot("week", 2, renamed, Value::Null)], vec![]);
    assert!(s.coach_apply("a", None, &answer, TODAY, NOW).unwrap());
    let routines = s.routines().unwrap();
    let given = routines.iter().find(|r| r.name == "Push day").unwrap();
    assert_eq!(given.exercises[0].sets[0].target.weight_grams, Some(20_000));
    assert_eq!(given.exercises[0].notes, "seat on 4");
    assert_eq!(given.exercises[1].sets[0].target.weight_grams, Some(40_000));
}

#[test]
fn an_answer_is_taken_whole_or_not_at_all() {
    let path = std::env::temp_dir().join(format!("brawno-answer-{}.db", std::process::id()));
    let _ = std::fs::remove_file(&path);
    let mut s = Store::open(path.to_str().unwrap()).unwrap();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    let (mut s, _) = client_in(s);
    send(&mut s);
    // The last write of an answer fails.
    rusqlite::Connection::open(&path)
        .unwrap()
        .execute_batch("CREATE TRIGGER full BEFORE UPDATE OF seq ON coach BEGIN SELECT RAISE(ABORT, 'full'); END")
        .unwrap();
    let given = week_value(
        "Next",
        &[Some(("Legs", "squat")), None, None, None, None, None, None],
    );
    let answer = training("1", 3, vec![slot("week", 3, given, Value::Null)], vec![]);
    let (week, routines) = (active(&s), s.routines().unwrap().len());
    assert!(s.coach_apply("a", None, &answer, TODAY, NOW).is_err());
    assert_eq!((active(&s), s.routines().unwrap().len()), (week, routines));
    assert_eq!(s.weeks().unwrap().len(), 1);
    drop(s);
    std::fs::remove_file(path).unwrap();
}

#[test]
fn a_client_no_longer_on_the_list_is_erased_even_if_an_old_service_says_to_keep() {
    let mut book = Book::open(":memory:").unwrap();
    let client = json!({"relation": "1", "person": {"id": "c", "name": "Anu"}, "from_ms": MONDAY,
        "sharing": {"history": false, "weight": false, "notes": false},
        "summary": {"planned": 0, "done": 0}});
    book.save_clients("t", &[json!({"items": [client], "active": 1}).to_string()])
        .unwrap();
    book.save_clients(
        "t",
        &[json!({"items": [], "kept": ["1"], "active": 0}).to_string()],
    )
    .unwrap();
    assert!(book.clients("t").unwrap().is_empty());
}

/// As `training`, with the service's time.
fn told(now: i64) -> String {
    json!({"relation": "1", "now": now, "seq": 1, "slots": [], "log": [], "lost": [], "weights": []})
        .to_string()
}

fn request(s: &mut Store, phone: i64) -> Option<(String, api::Sync)> {
    let body = s
        .coach_compose("a", TODAY, WEEK_OF, phone, false)
        .unwrap()?;
    let sync = serde_json::from_str(&body).unwrap();
    Some((body, sync))
}

#[test]
fn a_phone_that_is_ahead_sends_again_what_the_service_would_not_take() {
    let (mut s, _) = client();
    let service = NOW - 3 * DAY;
    // The workout of yesterday, by this phone's clock, is of a day to come for the service.
    let (body, first) = request(&mut s, NOW).unwrap();
    assert_eq!(first.workouts.len(), 1);
    s.coach_apply("a", Some(&body), &told(service), TODAY, NOW)
        .unwrap();
    assert!(
        request(&mut s, NOW).is_none(),
        "it waits, and is not tried again and again"
    );
    // The clock is put right, and time passes.
    s.coach_apply("a", None, &told(NOW), TODAY, NOW).unwrap();
    let (body, later) = request(&mut s, NOW).unwrap();
    assert_eq!(later.workouts.len(), 1);
    assert_eq!(later.sent_ms, NOW);
    s.coach_apply("a", Some(&body), &told(NOW), TODAY, NOW)
        .unwrap();
    assert!(request(&mut s, NOW).is_none());
}

#[test]
fn what_goes_while_the_clock_is_wrong_goes_again_with_the_services_time() {
    let (mut s, upper) = client();
    send(&mut s);
    let ahead = NOW + 3 * DAY;
    // A workout the service would take, and the deletion of one, sent by a clock ahead.
    let gone = s.workouts(None, 10).unwrap()[0].id;
    s.delete_workout(gone).unwrap();
    s.start_workout(Some(upper), MONDAY + 3_600_000).unwrap();
    finish_all(&mut s, MONDAY + 7_200_000);
    let (body, first) = request(&mut s, ahead).unwrap();
    assert_eq!((first.workouts.len(), first.removed.len()), (1, 1));
    s.coach_apply("a", Some(&body), &told(NOW), TODAY, ahead)
        .unwrap();
    let (body, again) = request(&mut s, ahead + 1000).unwrap();
    assert_eq!((again.workouts.len(), again.removed.len()), (1, 1));
    assert_eq!(again.sent_ms, NOW + 1000, "by the service's clock");
    s.coach_apply("a", Some(&body), &told(NOW + 1000), TODAY, ahead + 1000)
        .unwrap();
    assert!(request(&mut s, ahead + 2000).is_none());
}

#[test]
fn a_workout_just_past_the_services_limit_is_not_marked_as_sent() {
    let (mut s, upper) = client();
    send(&mut s);
    // Four minutes ahead, too little to count as wrong, and a workout right at the day's edge.
    let end = NOW + DAY + 120_000;
    s.start_workout(Some(upper), end - 60_000).unwrap();
    finish_all(&mut s, end);
    let (body, first) = request(&mut s, NOW + 240_000).unwrap();
    assert_eq!(first.workouts.len(), 1);
    s.coach_apply("a", Some(&body), &told(NOW), TODAY, NOW + 240_000)
        .unwrap();
    let (_, later) = request(&mut s, NOW + 600_000).unwrap();
    assert_eq!(later.workouts.len(), 1);
}

#[test]
fn a_clock_set_back_never_sends_an_earlier_time() {
    let (mut s, upper) = client();
    let (body, first) = request(&mut s, NOW).unwrap();
    s.coach_apply("a", Some(&body), &told(NOW), TODAY, NOW)
        .unwrap();
    // A few minutes back, and the workout just sent is deleted.
    let gone = s.workouts(None, 10).unwrap()[0].id;
    s.delete_workout(gone).unwrap();
    let (body, second) = request(&mut s, NOW - 180_000).unwrap();
    assert!(second.sent_ms > first.sent_ms, "{}", second.sent_ms);
    s.coach_apply("a", Some(&body), &told(NOW + 1000), TODAY, NOW - 180_000)
        .unwrap();
    s.start_workout(Some(upper), MONDAY + 3_600_000).unwrap();
    finish_all(&mut s, MONDAY + 7_200_000);
    let (_, third) = request(&mut s, NOW - 180_000).unwrap();
    assert!(third.sent_ms > second.sent_ms, "{}", third.sent_ms);
}

/// A store with a trainer and nothing trained, that took a week of A on Monday, B on Wednesday and
/// C on Friday today, a Wednesday: its first week begins with A today and B on Friday.
fn beginner() -> Store {
    let mut s = store();
    let routines = ["A", "B", "C"]
        .map(|n| routine(n, vec![item("press", vec![plan(kg(20, 10))])]))
        .to_vec();
    let days = vec![Some(0), None, Some(1), None, Some(2), None, None];
    let week = (28..=31)
        .map(|d| format!("2026-12-{d}"))
        .chain((1..=3).map(|d| format!("2027-01-0{d}")))
        .collect();
    s.use_plan_week("Plan".into(), routines, days, week, TODAY.into())
        .unwrap();
    s.coach_mine_set("a", &mine("1", false, false, false))
        .unwrap();
    s
}

/// What Wednesday and Friday of this week hold, and whether that shows as a change.
fn wednesday_and_friday(s: &Store) -> [(String, bool); 2] {
    let dates = (28..=31)
        .map(|d| format!("2026-12-{d}"))
        .chain((1..=3).map(|d| format!("2027-01-0{d}")))
        .collect();
    let starts = (0..=7).map(|d| MONDAY + d * DAY).collect();
    let days = s.week_view(starts, dates, 2).unwrap();
    let routines = s.routines().unwrap();
    [2, 4].map(|i| {
        let id = days[i].routine_id;
        let name = routines.iter().find(|r| Some(r.id) == id);
        (
            name.map(|r| r.name.clone()).unwrap_or_default(),
            days[i].changed,
        )
    })
}

fn shown(wednesday: &str, friday: &str) -> [(String, bool); 2] {
    [(wednesday.into(), false), (friday.into(), false)]
}

#[test]
fn a_trainer_sees_how_a_first_week_began() {
    let mut s = beginner();
    assert_eq!(wednesday_and_friday(&s), shown("A", "B"));
    let sent = compose(&mut s).unwrap();
    let folder = tempfile::tempdir().unwrap();
    let mut book = Book::open(folder.path().join("c.db").to_str().unwrap()).unwrap();
    book.save_clients("t", &[page(&[("1", "Anu")])]).unwrap();
    let held = sent
        .changes
        .iter()
        .map(|c| {
            let value: Value = serde_json::from_str(c.value.as_ref().unwrap().get()).unwrap();
            let mut held = slot(&c.key, 1, value, Value::Null);
            held["author"] = json!("client");
            held
        })
        .collect();
    book.apply_training("t", "1", None, &training("1", 1, held, vec![]))
        .unwrap();
    let view = book.view(&store(), "t", "1").unwrap();
    assert_eq!(
        wednesday_and_friday(&view).map(|d| d.0),
        ["A".to_string(), "B".to_string()]
    );
}

/// Sends what waits, and the service answers with those slots as it now holds them, which are the
/// client's own.
fn send_and_hear(s: &mut Store) {
    let body = s
        .coach_compose("a", TODAY, WEEK_OF, NOW, false)
        .unwrap()
        .unwrap();
    let sent: api::Sync = serde_json::from_str(&body).unwrap();
    let slots = sent
        .changes
        .iter()
        .map(|c| {
            let value: Value = serde_json::from_str(c.value.as_ref().unwrap().get()).unwrap();
            let mut held = slot(&c.key, 1, value, Value::Null);
            held["author"] = json!("client");
            held
        })
        .collect();
    let answer = training("1", 1, slots, vec![]);
    s.coach_apply("a", Some(&body), &answer, TODAY, NOW)
        .unwrap();
}

#[test]
fn a_trainer_changes_the_dates_of_a_first_week() {
    let mut s = beginner();
    send_and_hear(&mut s);
    // Wednesday as the week says: the written week, not the app's date again.
    let mut back = slot("date:2026-12-30", 2, Value::Null, Value::Null);
    back["as_week"] = json!(true);
    // Another workout on Friday.
    let legs = json!({"format": 1, "title": "Legs", "place": "gym", "days": 1, "routines":
        [{"name": "Legs", "exercises": [{"id": "squat", "sets": [{"reps": [5, 5], "rest": 90}]}]}]});
    let other = slot("date:2027-01-01", 2, legs, Value::Null);
    let answer = training("1", 2, vec![back, other], vec![]);
    s.coach_apply("a", None, &answer, TODAY, NOW).unwrap();
    assert_eq!(
        wednesday_and_friday(&s),
        [("B".into(), false), ("Legs".into(), true)]
    );
    assert!(compose(&mut s).is_none());
    // Undone, Friday is how the week began.
    s.clear_date("2027-01-01".into()).unwrap();
    assert_eq!(wednesday_and_friday(&s), shown("B", "B"));
}

#[test]
fn a_trainers_week_ends_the_dates_the_app_made() {
    let mut s = beginner();
    send_and_hear(&mut s);
    let legs = Some(("Legs", "squat"));
    let given = week_value("Plan", &[None, None, legs, None, legs, None, None]);
    let answer = training("1", 2, vec![slot("week", 2, given, Value::Null)], vec![]);
    s.coach_apply("a", None, &answer, TODAY, NOW).unwrap();
    assert_eq!(wednesday_and_friday(&s), shown("Legs", "Legs"));
    // The trainer is told that those dates are gone.
    let next = compose(&mut s).unwrap();
    let told: Vec<_> = next
        .changes
        .iter()
        .map(|c| (c.key.as_str(), c.as_week))
        .collect();
    assert_eq!(told, [("date:2027-01-01", true), ("date:2026-12-30", true)]);
}

#[test]
fn a_trainer_who_edits_exercises_leaves_the_first_weeks_order() {
    let mut s = beginner();
    send_and_hear(&mut s);
    // Friday has a workout of the trainer's own.
    let legs = json!({"format": 1, "title": "Legs", "place": "gym", "days": 1, "routines":
        [{"name": "Legs", "exercises": [{"id": "squat", "sets": [{"reps": [5, 5], "rest": 90}]}]}]});
    let other = slot("date:2027-01-01", 2, legs, Value::Null);
    s.coach_apply(
        "a",
        None,
        &training("1", 2, vec![other], vec![]),
        TODAY,
        NOW,
    )
    .unwrap();
    // The same week, with another exercise in A.
    let (a, b, c) = (
        Some(("A", "squat")),
        Some(("B", "press")),
        Some(("C", "press")),
    );
    let given = week_value("Plan", &[a, None, b, None, c, None, None]);
    let answer = training("1", 3, vec![slot("week", 3, given, Value::Null)], vec![]);
    s.coach_apply("a", None, &answer, TODAY, NOW).unwrap();
    assert_eq!(
        wednesday_and_friday(&s),
        [("A".into(), false), ("Legs".into(), true)]
    );
    let week = active(&s).days;
    let wednesday = s
        .routines()
        .unwrap()
        .into_iter()
        .find(|r| Some(r.id) == week[0])
        .unwrap();
    assert_eq!(wednesday.exercises[0].exercise_id, "squat");
    // Wednesday holds the edited one, not the old.
    let dates = (28..=31)
        .map(|d| format!("2026-12-{d}"))
        .chain((1..=3).map(|d| format!("2027-01-0{d}")))
        .collect();
    let days = s
        .week_view((0..=7).map(|d| MONDAY + d * DAY).collect(), dates, 2)
        .unwrap();
    assert_eq!(days[2].routine_id, week[0]);
    // Undone, Friday is how the week began, with the edited exercises.
    s.clear_date("2027-01-01".into()).unwrap();
    assert_eq!(wednesday_and_friday(&s), shown("A", "B"));
}

#[test]
fn an_ask_for_a_day_before_yesterday_is_over() {
    let folder = tempfile::tempdir().unwrap();
    let mut book = book(folder.path());
    let asked = |date: &str, version: i64| {
        let value = week_value("Day", &[Some(("Legs", "squat"))]);
        let mut held = slot(&format!("date:{date}"), version, value, Value::Null);
        held["was_as_week"] = json!(true);
        held["asked"] = json!(true);
        held
    };
    let slots = vec![asked("2026-12-28", 2), asked("2026-12-29", 3)];
    book.apply_training("t", "1", None, &training("1", 3, slots, vec![]))
        .unwrap();
    let waiting = book.waiting("t", "1", TODAY).unwrap();
    assert_eq!(waiting.asked, ["date:2026-12-29"]);
    assert_eq!(waiting.asks.len(), 1);
}
