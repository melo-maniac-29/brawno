//! Backup, restore and CSV. A file is never trusted.
mod common;
use common::*;
use fit_core::*;
use serde_json::{json, Value};

fn path(folder: &tempfile::TempDir, name: &str) -> String {
    folder.path().join(name).to_str().unwrap().to_string()
}

/// A store with one of everything a backup holds.
fn lived_in(s: &mut Store) {
    s.save_settings(Settings {
        theme: Theme::Light,
        pounds: true,
        rest_s: 120,
        welcomed: true,
        ..Default::default()
    })
    .unwrap();
    let own = |s: &mut Store, name: &str| {
        s.create_exercise(NewExercise {
            name: name.into(),
            kind: Kind::BodyweightAdded,
            muscle: "Lats".into(),
            clip_id: Some("row".into()),
        })
        .unwrap()
        .id
    };
    let kept = own(s, "Towel row");
    let gone = own(s, "Old one");
    own(s, "Never used");

    let legs = s
        .save_routine(routine("Legs", vec![item("squat", vec![plan(kg(60, 5))])]))
        .unwrap();
    let mut pull = item(&kept, vec![plan(kg(5, 8))]);
    pull.alternatives = vec!["row".into()];
    pull.notes = "slow".into();
    let pull = s.save_routine(routine("Pull", vec![pull])).unwrap();
    let push = s
        .save_routine(routine("Push", vec![item("press", vec![plan(kg(20, 10))])]))
        .unwrap();
    s.move_routine(push, 0).unwrap();

    s.start_workout(Some(pull), 1000).unwrap();
    finish_all(s, 2000);
    s.start_workout(None, 3000).unwrap();
    s.add_exercises(vec![gone.clone()]).unwrap();
    let set = s.active_workout().unwrap().unwrap().exercises[0].sets[0].id;
    s.set_values(set, kg(1, 3)).unwrap();
    s.complete_set(set, 3500).unwrap();
    s.finish_workout("With the old one".into(), "tired".into(), 4000, false)
        .unwrap();
    s.delete_exercise(&gone).unwrap();
    // The last routine done is deleted afterwards: the next one must not change.
    s.start_workout(Some(legs), 5000).unwrap();
    finish_all(s, 6000);
    s.delete_routine(legs).unwrap();
    s.add_body_weight(80_000, 100).unwrap();
}

/// What a person sees, without the row numbers, which restoring may change.
fn seen(s: &Store) -> Value {
    let names = |ids: &[String]| -> Vec<String> {
        ids.iter().map(|id| s.exercise(id).unwrap().name).collect()
    };
    let routines = s.routines().unwrap();
    let workouts: Vec<_> = s
        .workouts(None, 100)
        .unwrap()
        .into_iter()
        .map(|w| {
            let full = s.workout(w.id).unwrap();
            let exercises: Vec<_> = full
                .exercises
                .iter()
                .map(|e| {
                    let sets: Vec<_> = e
                        .sets
                        .iter()
                        .map(|s| json!([s.values, s.rest_s, s.done_at_ms]))
                        .collect();
                    json!([e.exercise.name, e.notes, names(&e.alternatives), sets])
                })
                .collect();
            json!([w.name, full.notes, w.started_ms, w.ended_ms, exercises])
        })
        .collect();
    json!({
        "settings": s.settings().unwrap(),
        "routines": routines.iter().map(|r| {
            let e: Vec<_> = r.exercises.iter()
                .map(|e| json!([names(std::slice::from_ref(&e.exercise_id)), e.notes, names(&e.alternatives), e.sets]))
                .collect();
            json!([r.name, e])
        }).collect::<Vec<_>>(),
        "library": s.exercises("", None).unwrap().iter().map(|e| e.name.clone()).collect::<Vec<_>>(),
        "workouts": workouts,
        "body": s.body_weights(0, i64::MAX).unwrap().iter().map(|w| (w.grams, w.at_ms)).collect::<Vec<_>>(),
    })
}

fn file_store(folder: &tempfile::TempDir, name: &str) -> Store {
    let mut s = Store::open(&path(folder, name)).unwrap();
    s.sync_catalog(CATALOG, KINDS, COMMON).unwrap();
    s
}

fn uids(folder: &tempfile::TempDir, name: &str) -> Vec<String> {
    let db = rusqlite::Connection::open(path(folder, name)).unwrap();
    let mut statement = db
        .prepare(
            "SELECT uid FROM exercises WHERE custom = 1 UNION ALL SELECT uid FROM routines
             UNION ALL SELECT uid FROM workouts UNION ALL SELECT uid FROM body_weights ORDER BY uid",
        )
        .unwrap();
    let found = statement.query_map([], |r| r.get(0)).unwrap();
    found.map(|u| u.unwrap()).collect()
}

#[test]
fn a_restored_backup_is_what_was_there_and_backs_up_to_the_same_text() {
    let folder = tempfile::tempdir().unwrap();
    let mut old = file_store(&folder, "old.db");
    lived_in(&mut old);
    let backup = old.write_backup(9000).unwrap();

    // A phone with other things on it, all of which go.
    let mut new = file_store(&folder, "new.db");
    upper(&mut new);
    new.start_workout(None, 1).unwrap();
    new.add_exercises(vec!["press".into()]).unwrap();
    new.discard_workout().unwrap();
    new.create_exercise(NewExercise {
        name: "Goes away".into(),
        kind: Kind::Duration,
        muscle: "Core".into(),
        clip_id: None,
    })
    .unwrap();
    new.add_body_weight(1000, 1).unwrap();

    new.restore_backup(&backup).unwrap();
    assert_eq!(seen(&new), seen(&old));
    assert_eq!(new.write_backup(9000).unwrap(), backup);
    // The unused hidden one is not there to begin with, so nothing differs.
    assert_eq!(uids(&folder, "new.db"), uids(&folder, "old.db"));
    // Restoring over itself works too, and the data file is still sound.
    new.restore_backup(&backup).unwrap();
    assert_eq!(new.write_backup(9000).unwrap(), backup);
}

#[test]
fn the_file_uses_names_not_row_numbers() {
    let mut s = store();
    lived_in(&mut s);
    let file: Value = serde_json::from_str(&s.write_backup(9000).unwrap()).unwrap();
    assert_eq!(file["format"], 1);
    assert_eq!(file["made_ms"], 9000);
    let own = file["exercises"].as_array().unwrap();
    let names: Vec<_> = own.iter().map(|e| e["name"].clone()).collect();
    // "Old one" is hidden but history uses it.
    assert_eq!(names, ["Towel row", "Old one", "Never used"]);
    assert_eq!(own[1]["hidden"], true);
    let kept = format!("own:{}", own[0]["uid"].as_str().unwrap());
    assert_eq!(file["routines"][1]["exercises"][0]["exercise"], kept);
    assert_eq!(file["routines"][1]["exercises"][0]["swaps"][0], "row");
    assert_eq!(file["workouts"][0]["routine"], file["routines"][1]["uid"]);
    assert_eq!(file["workouts"][2]["routine_deleted"], true);
}

#[test]
fn the_running_workout_is_left_out_and_stops_a_restore() {
    let mut s = store();
    lived_in(&mut s);
    let before = s.write_backup(1).unwrap();
    s.start_workout(None, 7000).unwrap();
    s.add_exercises(vec!["press".into()]).unwrap();
    assert_eq!(s.write_backup(1).unwrap(), before);
    let error = s.restore_backup(&before).unwrap_err().to_string();
    assert!(error.contains("workout is running"), "{error}");
    assert!(s.active_workout().unwrap().is_some());
    assert_eq!(s.look_at_backup(&before).unwrap().workouts, 3);
}

#[test]
fn a_look_says_what_is_inside() {
    let mut s = store();
    lived_in(&mut s);
    let backup = s.write_backup(9000).unwrap();
    assert_eq!(
        store().look_at_backup(&backup).unwrap(),
        BackupSummary {
            made_ms: 9000,
            exercises: 2,
            routines: 2,
            workouts: 3,
            body_weights: 1,
            weeks: 0,
            first_workout_ms: Some(1000),
            last_workout_ms: Some(5000),
        }
    );
}

/// Each change makes the file unusable, for a reason that names what is wrong.
#[test]
fn a_damaged_or_foreign_file_is_refused_and_changes_nothing() {
    let mut s = store();
    lived_in(&mut s);
    let good: Value = serde_json::from_str(&s.write_backup(9000).unwrap()).unwrap();
    let before = seen(&s);
    let uid = good["routines"][0]["uid"].clone();
    type Change = Box<dyn Fn(&mut Value)>;
    let set = |at: &'static str, to: Value| -> Change {
        Box::new(move |file| *file.pointer_mut(at).unwrap() = to.clone())
    };
    let cases: Vec<(&str, Change)> = vec![
        ("newer version", set("/format", json!(4))),
        ("not a backup", set("/format", json!("one"))),
        ("damaged", set("/format", json!(0))),
        ("damaged", set("/workouts", json!("gone"))),
        ("damaged", set("/workouts/0/started_ms", json!(-1))),
        ("damaged", set("/workouts/0/started_ms", json!(i64::MAX))),
        ("damaged", set("/workouts/0/ended_ms", json!(0))),
        ("damaged", set("/workouts/0/uid", json!("x"))),
        ("damaged", set("/routines/1/uid", uid)),
        ("damaged", set("/routines/0/name", json!("  "))),
        (
            "damaged",
            set("/routines/0/exercises/0/sets/0/reps", json!(-2)),
        ),
        (
            "damaged",
            set("/routines/0/exercises/0/sets/0/rest_s", json!(-2)),
        ),
        (
            "damaged",
            set("/workouts/0/exercises/0/sets/0/type", json!("new")),
        ),
        ("damaged", set("/body_weight/0/grams", json!(0))),
        ("damaged", set("/settings/rest_s", json!(-1))),
        ("damaged", set("/exercises/0/muscle", json!("Elbow"))),
        ("damaged", set("/workouts/0/routine", json!("0".repeat(32)))),
        (
            "does not know: flying",
            set("/workouts/0/exercises/0/exercise", json!("flying")),
        ),
        (
            "does not know: flying",
            set("/routines/1/exercises/0/swaps/0", json!("flying")),
        ),
        (
            "does not know: flying",
            set("/exercises/0/movement", json!("flying")),
        ),
        (
            "does not know",
            set(
                "/routines/0/exercises/0/exercise",
                json!(format!("own:{}", "0".repeat(32))),
            ),
        ),
    ];
    for (reason, change) in cases {
        let mut file = good.clone();
        change(&mut file);
        let text = file.to_string();
        for error in [
            s.restore_backup(&text).unwrap_err().to_string(),
            s.look_at_backup(&text).unwrap_err().to_string(),
        ] {
            assert!(error.contains(reason), "{reason}: {error}");
        }
    }
    let whole = good.to_string();
    for (reason, text) in [
        ("not a backup", String::new()),
        ("not a backup", "hello".into()),
        ("not a backup", r#"{"workouts":[]}"#.into()),
        ("not a backup", r#"{"format":1,"title":"A plan"}"#.into()),
        ("not a backup", whole[..whole.len() / 2].into()),
        ("too large", " ".repeat(64 * 1024 * 1024 + 1)),
    ] {
        let error = s.restore_backup(&text).unwrap_err().to_string();
        assert!(error.contains(reason), "{reason}: {error}");
    }
    assert_eq!(seen(&s), before);
}

#[test]
fn a_failure_while_writing_changes_nothing() {
    let folder = tempfile::tempdir().unwrap();
    let mut s = file_store(&folder, "data.db");
    lived_in(&mut s);
    let backup = s.write_backup(1).unwrap();
    let before = seen(&s);
    let db = rusqlite::Connection::open(path(&folder, "data.db")).unwrap();
    // Body weights are written last.
    db.execute_batch(
        "CREATE TRIGGER full BEFORE INSERT ON body_weights BEGIN SELECT RAISE(ABORT, 'full'); END;",
    )
    .unwrap();
    assert!(s.restore_backup(&backup).is_err());
    assert_eq!(seen(&s), before);
}

#[test]
fn fields_added_later_are_skipped() {
    let mut s = store();
    lived_in(&mut s);
    let mut file: Value = serde_json::from_str(&s.write_backup(1).unwrap()).unwrap();
    file["new"] = json!(true);
    file["workouts"][0]["mood"] = json!("good");
    s.restore_backup(&file.to_string()).unwrap();
}

#[test]
fn a_setting_that_is_gone_does_not_stop_a_restore() {
    let mut s = store();
    lived_in(&mut s);
    let mut file: Value = serde_json::from_str(&s.write_backup(1).unwrap()).unwrap();
    assert!(file["settings"].get("pointed_out").is_none());
    file["settings"]["pointed_out"] = json!(true);
    s.look_at_backup(&file.to_string()).unwrap();
    s.restore_backup(&file.to_string()).unwrap();
}

#[test]
fn a_kind_changed_by_a_later_catalogue_does_not_stop_a_restore() {
    let mut s = store();
    s.start_workout(None, 1).unwrap();
    s.add_exercises(vec!["press".into()]).unwrap();
    let set = s.active_workout().unwrap().unwrap().exercises[0].sets[0].id;
    s.set_values(set, kg(1, 3)).unwrap();
    s.complete_set(set, 2).unwrap();
    s.finish_workout("A".into(), String::new(), 3, false)
        .unwrap();
    let backup = s.write_backup(4).unwrap();
    s.sync_catalog(CATALOG, r#"{"press":"Duration"}"#, "[]")
        .unwrap();
    s.restore_backup(&backup).unwrap();
    assert_eq!(s.write_backup(4).unwrap(), backup);
}

#[test]
fn csv_has_one_row_for_each_done_set_and_no_formulas() {
    let mut s = store();
    let own = s
        .create_exercise(NewExercise {
            name: "=1+1".into(),
            kind: Kind::DistanceDuration,
            muscle: "Core".into(),
            clip_id: None,
        })
        .unwrap();
    s.start_workout(None, 86_400_000).unwrap();
    s.add_exercises(vec!["press".into(), own.id]).unwrap();
    let w = s.active_workout().unwrap().unwrap();
    let (press, run) = (&w.exercises[0].sets, &w.exercises[1].sets);
    s.set_values(
        press[0].id,
        Values {
            weight_grams: Some(22_500),
            reps: Some(8),
            ..Default::default()
        },
    )
    .unwrap();
    s.set_values(
        press[1].id,
        Values {
            weight_grams: Some(5),
            reps: Some(1),
            ..Default::default()
        },
    )
    .unwrap();
    s.set_values(
        run[0].id,
        Values {
            duration_s: Some(60),
            distance_m: Some(200),
            ..Default::default()
        },
    )
    .unwrap();
    for set in [&press[0], &press[1], &run[0]] {
        s.complete_set(set.id, 86_400_001).unwrap();
    }
    s.finish_workout("-Say \"hi\", all".into(), "@x".into(), 86_500_000, false)
        .unwrap();
    // Not finished, so not in it.
    s.start_workout(None, 90_000_000).unwrap();

    let csv = s.write_csv().unwrap();
    let lines: Vec<&str> = csv
        .strip_prefix('\u{feff}')
        .unwrap()
        .split("\r\n")
        .collect();
    assert_eq!(
        lines,
        [
            "started_utc,workout,exercise,set,set_type,weight_kg,reps,duration_s,distance_m,rest_s,exercise_notes,workout_notes,part",
            r#""1970-01-02 00:00:00","'-Say ""hi"", all","Dumbbell Bench Press",1,normal,22.5,8,,,90,"","'@x",workout"#,
            r#""1970-01-02 00:00:00","'-Say ""hi"", all","Dumbbell Bench Press",2,normal,0.005,1,,,90,"","'@x",workout"#,
            r#""1970-01-02 00:00:00","'-Say ""hi"", all","'=1+1",1,normal,,,60,200,90,"","'@x",workout"#,
            "",
        ]
    );
}

#[test]
fn a_backup_that_could_not_be_restored_is_not_made() {
    let mut s = store();
    s.add_body_weight(80_000, 1).unwrap();
    assert!(s.write_backup(2).is_ok());
    let said = format!("{:#}", s.write_backup(-1).unwrap_err());
    assert!(said.contains("could not be restored"), "{said}");
}

/// Two weeks, the second in use since Wednesday, and two changed dates.
fn with_weeks(s: &mut Store) {
    let ids: Vec<i64> = s.routines().unwrap().iter().map(|r| r.id).collect();
    let week = |name: &str, days: [Option<i64>; 7]| Week {
        id: 0,
        name: name.into(),
        days: days.into(),
        active: false,
    };
    let (a, b) = (Some(ids[0]), Some(ids[1]));
    s.save_week(
        week("Old", [b, None, None, None, None, None, a]),
        "2026-12-28".into(),
    )
    .unwrap();
    let now = s
        .save_week(
            week("Now", [a, b, a, None, None, None, None]),
            "2026-12-28".into(),
        )
        .unwrap();
    s.use_week(now, "2026-12-30".into()).unwrap();
    s.set_date("2026-12-31".into(), b).unwrap();
    s.set_date("2027-01-01".into(), None).unwrap();
}

/// Weeks and this week's days by routine names, which restoring keeps.
fn planned(s: &Store) -> Value {
    let routines = s.routines().unwrap();
    let name =
        |id: &Option<i64>| id.map(|id| routines.iter().find(|r| r.id == id).unwrap().name.clone());
    let weeks: Vec<_> = s
        .weeks()
        .unwrap()
        .iter()
        .map(|w| {
            json!([
                w.name,
                w.active,
                w.days.iter().map(name).collect::<Vec<_>>()
            ])
        })
        .collect();
    let dates = [28, 29, 30, 31].map(|d| format!("2026-12-{d}"));
    let dates = dates
        .into_iter()
        .chain([1, 2, 3].map(|d| format!("2027-01-0{d}")))
        .collect();
    let days: Vec<_> = s
        .week_view((0..8).collect(), dates, 6)
        .unwrap()
        .iter()
        .map(|d| json!([name(&d.routine_id), d.changed, d.missed]))
        .collect();
    json!([weeks, days])
}

#[test]
fn weeks_and_date_changes_are_restored_by_uid_over_others() {
    let mut old = store();
    lived_in(&mut old);
    with_weeks(&mut old);
    let backup = old.write_backup(9000).unwrap();
    let file: Value = serde_json::from_str(&backup).unwrap();
    // Raised, so an app that would drop them refuses the file instead.
    assert_eq!(file["format"], 2);
    assert_eq!(file["weeks"][1]["active_since"], "2026-12-30");
    assert_eq!(file["weeks"][1]["days"][0], file["routines"][0]["uid"]);
    assert_eq!(file["weeks"][1]["days"][3], Value::Null);
    assert_eq!(
        file["day_changes"][0]["routine"],
        file["routines"][1]["uid"]
    );
    assert!(file["day_changes"][1].get("routine").is_none());

    // Other row numbers, another active week and another change.
    let mut new = store();
    let other = upper(&mut new);
    let mut days = vec![None; 7];
    days[0] = Some(other);
    let id = new
        .save_week(
            Week {
                id: 0,
                name: "Theirs".into(),
                days,
                active: false,
            },
            "2026-12-28".into(),
        )
        .unwrap();
    new.use_week(id, "2026-12-28".into()).unwrap();
    new.set_date("2027-01-03".into(), Some(other)).unwrap();

    assert_eq!(new.look_at_backup(&backup).unwrap().weeks, 2);
    new.restore_backup(&backup).unwrap();
    assert_eq!(planned(&new), planned(&old));
    assert_eq!(new.write_backup(9000).unwrap(), backup);
}

#[test]
fn a_backup_without_weeks_stays_readable_by_older_apps_and_restores_none() {
    let mut old = store();
    lived_in(&mut old);
    let backup = old.write_backup(9000).unwrap();
    let file: Value = serde_json::from_str(&backup).unwrap();
    assert_eq!(file["format"], 1);
    assert!(file.get("weeks").is_none() && file.get("day_changes").is_none());

    let mut new = store();
    upper(&mut new);
    new.save_week(
        Week {
            id: 0,
            name: "Goes away".into(),
            days: vec![None; 7],
            active: false,
        },
        "2026-12-28".into(),
    )
    .unwrap();
    new.set_date("2026-12-29".into(), None).unwrap();
    new.restore_backup(&backup).unwrap();
    assert!(new.weeks().unwrap().is_empty());
    assert_eq!(new.write_backup(9000).unwrap(), backup);
}

#[test]
fn a_damaged_week_is_refused_and_changes_nothing() {
    let mut s = store();
    lived_in(&mut s);
    with_weeks(&mut s);
    let good: Value = serde_json::from_str(&s.write_backup(9000).unwrap()).unwrap();
    let before = (seen(&s), planned(&s));
    for (at, to) in [
        ("/weeks/0/name", json!(" ")),
        ("/weeks/0/uid", json!("x")),
        ("/weeks/0/uid", good["weeks"][1]["uid"].clone()),
        ("/weeks/0/days", json!([null, null])),
        ("/weeks/0/days/0", json!("0".repeat(32))),
        ("/weeks/1/active_since", json!("today")),
        ("/day_changes/0/date", json!("2026-13-01")),
        ("/day_changes/0/date", json!("2027-01-01")),
        ("/day_changes/0/routine", json!("0".repeat(32))),
    ] {
        let mut file = good.clone();
        *file.pointer_mut(at).unwrap() = to.clone();
        let error = s.restore_backup(&file.to_string()).unwrap_err().to_string();
        assert!(error.contains("damaged"), "{at} {to}: {error}");
    }
    let mut two = good.clone();
    two["weeks"][0]["active_since"] = json!("2026-12-28");
    let error = s.restore_backup(&two.to_string()).unwrap_err().to_string();
    assert!(error.contains("damaged"), "{error}");
    assert_eq!((seen(&s), planned(&s)), before);
}

#[test]
fn a_cleared_note_stays_cleared_in_a_restored_backup() {
    let mut s = store();
    let day = upper(&mut s);
    let w = s.start_workout(Some(day), 1000).unwrap();
    s.set_note(w.exercises[0].id, "Seat on 4".into()).unwrap();
    finish_all(&mut s, 2000);
    let w = s.start_workout(Some(day), 3000).unwrap();
    s.clear_note(w.exercises[0].id).unwrap();
    finish_all(&mut s, 4000);
    let text = s.write_backup(1).unwrap();

    let note = |s: &mut Store| {
        let day = s.routines().unwrap()[0].id;
        let w = s.start_workout(Some(day), 9000).unwrap();
        s.discard_workout().unwrap();
        w.exercises[0].last_note.clone()
    };
    let mut fresh = store();
    fresh.restore_backup(&text).unwrap();
    assert_eq!(note(&mut fresh), None);
    assert_eq!(fresh.write_backup(1).unwrap(), text);

    // A file from before has none.
    let mut file: Value = serde_json::from_str(&text).unwrap();
    let settings = file["settings"].as_object_mut().unwrap();
    assert!(settings.remove("notes_cleared").is_some());
    fresh.restore_backup(&file.to_string()).unwrap();
    assert_eq!(note(&mut fresh).as_deref(), Some("Seat on 4"));
}

/// A first week: it began on Wednesday the 30th with its first workout, on two dates of the app's.
fn first_week(s: &mut Store) {
    let routines = ["A", "B"]
        .map(|n| routine(n, vec![item("press", vec![plan(kg(20, 10))])]))
        .to_vec();
    let days = vec![Some(0), None, Some(1), None, None, None, None];
    let week = [
        "2026-12-28",
        "2026-12-29",
        "2026-12-30",
        "2026-12-31",
        "2027-01-01",
        "2027-01-02",
        "2027-01-03",
    ]
    .map(String::from)
    .to_vec();
    s.use_plan_week("Plan".into(), routines, days, week, "2026-12-30".into())
        .unwrap();
}

#[test]
fn a_restore_keeps_which_dates_the_app_made() {
    let mut old = store();
    first_week(&mut old);
    let b = old.routines().unwrap()[1].id;
    // Somebody puts another workout on the app's date.
    old.set_date("2026-12-30".into(), Some(b)).unwrap();
    let backup = old.write_backup(9000).unwrap();
    let file: Value = serde_json::from_str(&backup).unwrap();
    assert_eq!(
        file["day_changes"][0]["app_routine"],
        file["routines"][0]["uid"]
    );

    let mut new = store();
    new.restore_backup(&backup).unwrap();
    assert_eq!(planned(&new), planned(&old));
    assert_eq!(new.write_backup(9000).unwrap(), backup);
    new.clear_date("2026-12-30".into()).unwrap();
    old.clear_date("2026-12-30".into()).unwrap();
    assert_eq!(planned(&new), planned(&old));
    assert_eq!(planned(&new)[1][2], json!(["A", false, true]));

    // A file from before the mark: its dates are somebody's.
    let mut before = file;
    for change in before["day_changes"].as_array_mut().unwrap() {
        change.as_object_mut().unwrap().remove("app_routine");
    }
    new.restore_backup(&before.to_string()).unwrap();
    assert_eq!(planned(&new)[1][2], json!(["B", true, true]));

    // A routine the file does not hold is not taken.
    before["day_changes"][0]["app_routine"] = json!("0".repeat(32));
    assert!(new.restore_backup(&before.to_string()).is_err());
}

#[test]
fn the_training_day_alert_comes_back_and_a_file_without_it_leaves_it_unasked() {
    let folder = tempfile::tempdir().unwrap();
    let mut s = file_store(&folder, "a.db");
    let old = s.write_backup(1000).unwrap();
    assert!(!old.contains("training_alert"), "unasked is not written");
    let mut settings = s.settings().unwrap();
    settings.training_alert = Some(true);
    s.save_settings(settings).unwrap();
    let new = s.write_backup(2000).unwrap();

    let mut other = file_store(&folder, "b.db");
    other.restore_backup(&new).unwrap();
    assert_eq!(other.settings().unwrap().training_alert, Some(true));
    other.restore_backup(&old).unwrap();
    assert_eq!(other.settings().unwrap().training_alert, None);
}

#[test]
fn the_chosen_bar_comes_back_and_a_file_without_it_leaves_the_usual_one() {
    let folder = tempfile::tempdir().unwrap();
    let mut s = file_store(&folder, "a.db");
    let old = s.write_backup(1000).unwrap();
    assert!(!old.contains("bar_grams"), "the usual bar is not written");
    let mut settings = s.settings().unwrap();
    settings.bar_grams = Some(15_000);
    s.save_settings(settings).unwrap();
    let new = s.write_backup(2000).unwrap();

    let mut other = file_store(&folder, "b.db");
    other.restore_backup(&new).unwrap();
    assert_eq!(other.settings().unwrap().bar_grams, Some(15_000));
    other.restore_backup(&old).unwrap();
    assert_eq!(other.settings().unwrap().bar_grams, None);
}
