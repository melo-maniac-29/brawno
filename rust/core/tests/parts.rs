//! Warm up, workout and stretch: the three parts of a routine and a workout.
mod common;
use common::*;
use fit_core::*;

const EXTRA: &str = r#",
 {"id":"treadmill","name":"Treadmill Walk","muscles":[{"name":"Quads","share":1.0}],"mistakes":[]},
 {"id":"doorway","name":"Chest Stretch","muscles":[{"name":"Chest","share":1.0}],"mistakes":[]}]"#;

fn store() -> Store {
    let mut s = Store::open(":memory:").unwrap();
    let catalog = format!("{}{EXTRA}", CATALOG.trim_end().trim_end_matches(']'));
    let kinds = r#"{"plank":"Duration","treadmill":"DistanceDuration","doorway":"Duration"}"#;
    s.sync_catalog(&catalog, kinds, COMMON).unwrap();
    s
}

fn timed(seconds: i64) -> PlannedSet {
    PlannedSet {
        rest_s: 0,
        ..plan(Values {
            duration_s: Some(seconds),
            ..Default::default()
        })
    }
}

fn warm(id: &str, set: PlannedSet) -> RoutineExercise {
    RoutineExercise {
        section: Section::WarmUp,
        ..item(id, vec![set])
    }
}

fn stretch(id: &str, set: PlannedSet) -> RoutineExercise {
    RoutineExercise {
        section: Section::Stretch,
        ..item(id, vec![set])
    }
}

/// Treadmill, then press and row with one set each, then a chest stretch.
fn full(s: &mut Store) -> i64 {
    s.save_routine(routine(
        "Push",
        vec![
            warm("treadmill", timed(300)),
            item("press", vec![plan(kg(20, 10))]),
            item("row", vec![plan(kg(40, 12))]),
            stretch("doorway", timed(30)),
        ],
    ))
    .unwrap()
}

fn running(s: &Store) -> Workout {
    s.active_workout().unwrap().unwrap()
}

fn ids(w: &Workout) -> Vec<&str> {
    w.exercises.iter().map(|e| e.exercise.id.as_str()).collect()
}

fn current(w: &Workout) -> &str {
    w.exercises
        .iter()
        .find(|e| e.sets.iter().any(|s| Some(s.id) == w.current_set))
        .map_or("", |e| &e.exercise.id)
}

fn set_of(w: &Workout, id: &str) -> i64 {
    w.exercises
        .iter()
        .find(|e| e.exercise.id == id)
        .unwrap()
        .sets[0]
        .id
}

fn tick(s: &mut Store, id: &str) -> Workout {
    let set = set_of(&running(s), id);
    s.complete_set(set, 5).unwrap()
}

#[test]
fn a_routine_is_kept_in_the_order_of_its_parts() {
    let mut s = store();
    let id = s
        .save_routine(routine(
            "Mixed",
            vec![
                stretch("doorway", timed(30)),
                item("row", vec![plan(kg(40, 12))]),
                warm("treadmill", timed(300)),
                item("press", vec![plan(kg(20, 10))]),
                warm("plank", timed(20)),
            ],
        ))
        .unwrap();
    let kept = s.routines().unwrap().remove(0);
    assert_eq!(kept.id, id);
    let order: Vec<_> = kept
        .exercises
        .iter()
        .map(|e| (e.exercise_id.as_str(), e.section))
        .collect();
    assert_eq!(
        order,
        [
            ("treadmill", Section::WarmUp),
            ("plank", Section::WarmUp),
            ("row", Section::Workout),
            ("press", Section::Workout),
            ("doorway", Section::Stretch),
        ]
    );
}

#[test]
fn a_plan_file_says_the_part_and_leaving_it_out_means_the_workout() {
    let mut s = store();
    let json = r#"{"format":1,"title":"Full","place":"gym","days":1,"routines":[{"name":"A","exercises":[
      {"id":"doorway","part":"stretch","sets":[{"seconds":30,"rest":0}]},
      {"id":"press","sets":[{"reps":[10,10],"rest":60}]},
      {"id":"treadmill","part":"warm-up","sets":[{"seconds":300,"rest":0}]},
      {"id":"row","part":"workout","sets":[{"reps":[10,10],"rest":60}]}]}]}"#;
    s.check_plan(json).unwrap();
    let plan = s.read_plan(json).unwrap();
    let parts: Vec<_> = plan.routines[0]
        .exercises
        .iter()
        .map(|e| (e.exercise_id.as_str(), e.section))
        .collect();
    assert_eq!(
        parts,
        [
            ("treadmill", Section::WarmUp),
            ("press", Section::Workout),
            ("row", Section::Workout),
            ("doorway", Section::Stretch),
        ]
    );
    let written = s.write_plan(plan.clone()).unwrap();
    assert_eq!(written.matches("\"part\"").count(), 2, "{written}");
    assert!(written.contains(r#""part": "warm-up""#) && written.contains(r#""part": "stretch""#));
    assert_eq!(s.read_plan(&written).unwrap().routines, plan.routines);
}

#[test]
fn a_workout_goes_from_the_warm_up_to_the_stretch() {
    let mut s = store();
    let id = full(&mut s);
    let w = s.start_workout(Some(id), 1).unwrap();
    let parts: Vec<_> = w.exercises.iter().map(|e| e.section).collect();
    assert_eq!(
        parts,
        [
            Section::WarmUp,
            Section::Workout,
            Section::Workout,
            Section::Stretch
        ]
    );
    assert_eq!(current(&w), "treadmill");
    assert_eq!(current(&tick(&mut s, "treadmill")), "press");
    assert_eq!(current(&tick(&mut s, "press")), "row");
    assert_eq!(current(&tick(&mut s, "row")), "doorway");
}

#[test]
fn a_warm_up_left_behind_is_not_asked_for_again() {
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), 1).unwrap();
    tick(&mut s, "press");
    assert_eq!(current(&tick(&mut s, "row")), "doorway");
    // Nothing further on is left; the treadmill was passed by.
    assert_eq!(current(&tick(&mut s, "doorway")), "doorway");
}

#[test]
fn a_part_is_skipped_at_once_and_can_be_brought_back() {
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), 1).unwrap();
    let w = s.skip_part(Section::WarmUp, true).unwrap();
    assert_eq!(current(&w), "press");
    assert!(w.exercises[0].skipped && !w.exercises[1].skipped);
    let w = s.skip_part(Section::WarmUp, false).unwrap();
    assert!(!w.exercises[0].skipped);
    assert_eq!(current(&w), "treadmill");

    s.skip_part(Section::WarmUp, true).unwrap();
    tick(&mut s, "press");
    tick(&mut s, "row");
    let w = s.skip_part(Section::Stretch, true).unwrap();
    assert!(w.exercises[3].skipped);
    assert_eq!(w.rest, None);
    let check = s.finish_check().unwrap();
    assert_eq!(
        (check.done, check.undone, check.routine_changed),
        (2, 0, false)
    );
    // Done after all: it is a part of the workout again.
    let w = tick(&mut s, "doorway");
    assert!(!w.exercises[3].skipped);
}

#[test]
fn only_the_workout_part_is_missed_when_finishing() {
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), 1).unwrap();
    tick(&mut s, "press");
    let check = s.finish_check().unwrap();
    assert_eq!((check.done, check.undone), (1, 1));
}

#[test]
fn skipping_and_updating_leave_the_routine_whole() {
    let mut s = store();
    let id = full(&mut s);
    let before = s.routines().unwrap();
    s.start_workout(Some(id), 1).unwrap();
    s.skip_part(Section::WarmUp, true).unwrap();
    tick(&mut s, "press");
    s.skip_part(Section::Stretch, true).unwrap();
    s.finish_workout("Push".into(), String::new(), 10, true)
        .unwrap();
    assert_eq!(s.routines().unwrap(), before);
}

#[test]
fn warm_up_and_stretch_count_for_nothing_but_stay_in_history() {
    let mut s = store();
    let id = full(&mut s);
    for start in [1_000, 2_000] {
        s.start_workout(Some(id), start).unwrap();
        // The second time everything is better.
        let w = running(&s);
        for e in ["treadmill", "doorway"] {
            let set = w.exercises.iter().find(|x| x.exercise.id == e).unwrap();
            let mut values = set.sets[0].values.clone();
            values.duration_s = values.duration_s.map(|d| d + start / 1000);
            s.set_values(set.sets[0].id, values).unwrap();
        }
        finish_all(&mut s, start + 500);
    }
    s.start_workout(Some(id), 3_000).unwrap();
    let w = running(&s);
    let press = set_of(&w, "press");
    s.set_values(press, kg(30, 10)).unwrap();
    for e in ["treadmill", "doorway"] {
        let mut values = w
            .exercises
            .iter()
            .find(|x| x.exercise.id == e)
            .unwrap()
            .sets[0]
            .values
            .clone();
        values.duration_s = Some(999);
        s.set_values(set_of(&w, e), values).unwrap();
    }
    let w = running(&s);
    for e in ["treadmill", "press", "doorway"] {
        let w = tick(&mut s, e);
        let row = w.exercises.iter().find(|x| x.exercise.id == e).unwrap();
        assert_eq!(row.sets[0].records.is_empty(), e != "press", "{e}");
    }
    assert_eq!(w.exercises.len(), 4);
    let last = s
        .finish_workout("Push".into(), String::new(), 3_500, false)
        .unwrap();

    let sets: Vec<_> = s
        .muscle_sets(0, 10_000)
        .unwrap()
        .into_iter()
        .map(|m| (m.muscle, m.sets))
        .collect();
    // Press is chest, row is back: three and two. No quads from the treadmill.
    assert_eq!(sets, [("Chest".into(), 3), ("Upper Back".into(), 2)],);
    assert!(s.exercise_records("treadmill").unwrap().is_empty());
    assert!(s.exercise_progress("doorway", 0).unwrap().is_empty());
    let most: Vec<_> = s
        .most_done(0, 10)
        .unwrap()
        .into_iter()
        .map(|d| d.exercise.id)
        .collect();
    assert_eq!(most, ["press", "row"]);
    let summary = s.workouts(None, 1).unwrap().remove(0);
    assert_eq!((summary.id, summary.sets), (last, 1));
    assert_eq!(
        summary.exercise_ids,
        ["press", "treadmill", "doorway"],
        "what was trained stands for the workout"
    );
    // The minutes are there to be looked at.
    let walks = s.exercise_history("treadmill", None, 10).unwrap();
    assert_eq!(walks.len(), 3);
    assert_eq!(walks[0].sets[0].duration_s, Some(999));
}

#[test]
fn last_time_keeps_warm_ups_and_work_apart() {
    let mut s = store();
    let work = s
        .save_routine(routine(
            "Work",
            vec![item("press", vec![plan(Values::default())])],
        ))
        .unwrap();
    s.start_workout(Some(work), 1).unwrap();
    s.set_values(set_of(&running(&s), "press"), kg(30, 8))
        .unwrap();
    finish_all(&mut s, 10);
    let light = s
        .save_routine(routine(
            "Light",
            vec![warm("press", plan(Values::default()))],
        ))
        .unwrap();
    s.start_workout(Some(light), 20).unwrap();
    s.set_values(set_of(&running(&s), "press"), kg(5, 15))
        .unwrap();
    finish_all(&mut s, 30);

    let w = s.start_workout(Some(work), 40).unwrap();
    assert_eq!(w.exercises[0].sets[0].values, kg(30, 8));
    assert_eq!(w.exercises[0].sets[0].previous, Some(kg(30, 8)));
    s.discard_workout().unwrap();
    let w = s.start_workout(Some(light), 50).unwrap();
    assert_eq!(w.exercises[0].sets[0].values, kg(5, 15));
}

#[test]
fn a_warm_up_alone_still_fills_the_first_working_set() {
    let mut s = store();
    let light = s
        .save_routine(routine("Light", vec![warm("plank", timed(20))]))
        .unwrap();
    s.start_workout(Some(light), 1).unwrap();
    finish_all(&mut s, 10);
    s.start_workout(None, 20).unwrap();
    let w = s.add_exercises(vec!["plank".into()]).unwrap();
    assert_eq!(w.exercises[0].sets[0].values.duration_s, None);
}

#[test]
fn what_is_added_or_moved_on_the_way_stays_in_its_part() {
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), 1).unwrap();
    let w = s.add_exercises(vec!["squat".into()]).unwrap();
    assert_eq!(ids(&w), ["treadmill", "press", "row", "squat", "doorway"]);
    assert_eq!(w.exercises[3].section, Section::Workout);
    let squat = w.exercises[3].id;
    let w = s.move_exercise(squat, 0).unwrap();
    assert_eq!(ids(&w), ["treadmill", "squat", "press", "row", "doorway"]);
    let w = s.move_exercise(squat, 9).unwrap();
    assert_eq!(ids(&w), ["treadmill", "press", "row", "squat", "doorway"]);
    let treadmill = w.exercises[0].id;
    let w = s.replace_exercise(treadmill, "plank".into()).unwrap();
    assert_eq!(w.exercises[0].section, Section::WarmUp);
    let w = s.swap_exercise(w.exercises[4].id, "plank".into()).unwrap();
    assert_eq!(w.exercises[4].section, Section::Stretch);

    for e in &w.exercises {
        for set in &e.sets {
            let mut values = set.values.clone();
            values.reps = values.reps.or(Some(5));
            values.duration_s = values.duration_s.or(Some(5));
            s.set_values(set.id, values).unwrap();
            s.complete_set(set.id, 5).unwrap();
        }
    }
    s.finish_workout("Push".into(), String::new(), 10, true)
        .unwrap();
    let parts: Vec<_> = s.routines().unwrap()[0]
        .exercises
        .iter()
        .map(|e| e.section)
        .collect();
    assert_eq!(
        parts,
        [
            Section::WarmUp,
            Section::Workout,
            Section::Workout,
            Section::Workout,
            Section::Stretch
        ]
    );
}

#[test]
fn parts_stay_through_doing_it_again_editing_and_a_backup() {
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), 1_000).unwrap();
    let done = finish_all(&mut s, 2_000);
    let parts = [
        Section::WarmUp,
        Section::Workout,
        Section::Workout,
        Section::Stretch,
    ];
    let of = |w: &Workout| w.exercises.iter().map(|e| e.section).collect::<Vec<_>>();

    let again = s.repeat_workout(done, 3_000).unwrap();
    assert_eq!(of(&again), parts);
    s.discard_workout().unwrap();

    let mut edited = s.workout(done).unwrap();
    edited.notes = "Good".into();
    s.edit_workout(edited).unwrap();
    assert_eq!(of(&s.workout(done).unwrap()), parts);

    let backup = s.write_backup(5_000).unwrap();
    assert_eq!(backup.matches("\"part\"").count(), 4, "{backup}");
    let mut other = store();
    other.restore_backup(&backup).unwrap();
    let back = other.workouts(None, 1).unwrap()[0].id;
    assert_eq!(of(&other.workout(back).unwrap()), parts);
    assert_eq!(
        other.routines().unwrap()[0].exercises,
        s.routines().unwrap()[0].exercises
    );
}

#[test]
fn a_saved_routine_with_other_parts_is_another_routine() {
    let mut s = store();
    let one = routine("A", vec![item("plank", vec![timed(30)])]);
    let first = s.keep_routine(one.clone()).unwrap();
    assert_eq!(s.keep_routine(one.clone()).unwrap(), first);
    let other = routine("A", vec![stretch("plank", timed(30))]);
    assert_ne!(s.keep_routine(other).unwrap(), first);
}

#[test]
fn a_week_shows_the_work_and_not_the_warm_up() {
    const DAY: i64 = 86_400_000;
    const MONDAY: i64 = 1_798_416_000_000;
    let days = |from: i64| (0..8).map(|i| from + i * DAY).collect::<Vec<_>>();
    let dates = |first: u32| {
        (first..first + 7)
            .map(|d| format!("2027-03-{d:02}"))
            .collect::<Vec<_>>()
    };
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), MONDAY).unwrap();
    finish_all(&mut s, MONDAY + 1);
    let overview = s
        .week_overview(days(MONDAY), dates(1), dates(8), 0)
        .unwrap();
    assert_eq!(overview.done[0].sets, 2);
    assert_eq!(overview.done[0].picture.as_deref(), Some("press"));
}

#[test]
fn a_stretch_is_not_counted_as_planned_work() {
    const DAY: i64 = 86_400_000;
    const MONDAY: i64 = 1_798_416_000_000;
    let starts: Vec<i64> = (0..8).map(|i| MONDAY + i * DAY).collect();
    let dates: Vec<String> = (1..8).map(|d| format!("2027-03-{d:02}")).collect();
    let mut s = store();
    // Legs are planned four times over, but only as stretching.
    let legs = s
        .save_routine(routine(
            "Legs",
            vec![
                RoutineExercise {
                    section: Section::Stretch,
                    ..item("squat", vec![plan(kg(50, 5)); 4])
                },
                item("press", vec![plan(kg(20, 10)); 4]),
            ],
        ))
        .unwrap();
    let week = vec![Some(legs), None, None, None, None, None, None];
    let id = s
        .save_week(
            Week {
                id: 0,
                name: "W".into(),
                days: week,
                active: false,
            },
            dates[0].clone(),
        )
        .unwrap();
    s.use_week(id, dates[0].clone()).unwrap();
    // The chest is trained; nothing else was ever planned, so nothing is behind.
    s.start_workout(Some(legs), MONDAY).unwrap();
    s.skip_part(Section::Stretch, true).unwrap();
    finish_all(&mut s, MONDAY + 1);
    assert_eq!(s.low_group(starts, dates, 6).unwrap(), None);
}

#[test]
fn a_heavier_warm_up_of_a_lift_beats_no_record() {
    let mut s = store();
    let work = s
        .save_routine(routine("Work", vec![item("press", vec![plan(kg(20, 10))])]))
        .unwrap();
    s.start_workout(Some(work), 1).unwrap();
    finish_all(&mut s, 10);
    s.start_workout(None, 20).unwrap();
    s.discard_workout().unwrap();
    let light = s
        .save_routine(routine("Light", vec![warm("press", plan(kg(20, 10)))]))
        .unwrap();
    s.start_workout(Some(light), 30).unwrap();
    s.set_values(set_of(&running(&s), "press"), kg(90, 10))
        .unwrap();
    assert!(tick(&mut s, "press").exercises[0].sets[0]
        .records
        .is_empty());
}

#[test]
fn picking_a_set_brings_its_part_back_and_a_done_part_is_never_skipped() {
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), 1).unwrap();
    let w = s.skip_part(Section::Stretch, true).unwrap();
    assert!(w.exercises[3].skipped);
    let w = s.select_set(set_of(&w, "doorway")).unwrap();
    assert!(!w.exercises[3].skipped);

    tick(&mut s, "treadmill");
    let w = s.skip_part(Section::WarmUp, true).unwrap();
    assert!(!w.exercises[0].skipped, "what was done was not skipped");
}

fn of_kilos(w: &Workout, row: usize) -> Vec<Option<i64>> {
    w.exercises[row]
        .sets
        .iter()
        .map(|s| s.values.weight_grams.map(|g| g / 1000))
        .collect()
}

fn previous_kilos(w: &Workout, row: usize) -> Vec<Option<i64>> {
    w.exercises[row]
        .sets
        .iter()
        .map(|s| s.previous.as_ref()?.weight_grams.map(|g| g / 1000))
        .collect()
}

/// Bench press to warm up at 5 kg, then 20, 30 and 40 kg of it, done once.
fn press_on_both_sides(s: &mut Store) -> i64 {
    let id = s
        .save_routine(routine(
            "Both",
            vec![
                warm("press", plan(Values::default())),
                item("press", vec![plan(Values::default()); 3]),
            ],
        ))
        .unwrap();
    let w = s.start_workout(Some(id), 1).unwrap();
    let sets = w.exercises.iter().flat_map(|e| &e.sets);
    for (set, kilos) in sets.zip([5, 20, 30, 40]) {
        s.set_values(set.id, kg(kilos, 8)).unwrap();
    }
    finish_all(s, 10);
    id
}

#[test]
fn the_same_exercise_to_warm_up_and_to_train_keeps_two_histories() {
    let mut s = store();
    let id = press_on_both_sides(&mut s);
    let old = s.workouts(None, 1).unwrap()[0].id;
    let check = |w: &Workout| {
        assert_eq!(of_kilos(w, 0), [Some(5)]);
        assert_eq!(of_kilos(w, 1), [Some(20), Some(30), Some(40)]);
        assert_eq!(previous_kilos(w, 0), [Some(5)]);
        assert_eq!(previous_kilos(w, 1), [Some(20), Some(30), Some(40)]);
    };
    check(&s.start_workout(Some(id), 20).unwrap());
    s.discard_workout().unwrap();
    check(&s.repeat_workout(old, 30).unwrap());
    s.discard_workout().unwrap();

    // Away to another exercise and back.
    let w = s.start_workout(Some(id), 40).unwrap();
    let work = w.exercises[1].id;
    s.swap_exercise(work, "row".into()).unwrap();
    check(&s.swap_exercise(work, "press".into()).unwrap());

    // A set added, and one added to a row that has none left.
    let w = s.add_set(work).unwrap();
    assert_eq!(previous_kilos(&w, 1)[3], None);
    for set in &w.exercises[1].sets {
        s.remove_set(set.id).unwrap();
    }
    assert_eq!(of_kilos(&s.add_set(work).unwrap(), 1), [Some(20)]);
    // Added as another exercise, it comes after the working sets there are.
    let w = s.add_exercises(vec!["press".into()]).unwrap();
    assert_eq!(of_kilos(&w, 2), [Some(30), Some(40), Some(40)]);
}

#[test]
fn leaving_a_done_set_goes_where_ticking_would() {
    let mut s = store();
    let id = full(&mut s);
    let w = s.start_workout(Some(id), 1).unwrap();
    let press = set_of(&w, "press");
    // A warm-up passed over.
    tick(&mut s, "press");
    s.select_set(press).unwrap();
    assert_eq!(current(&s.leave_done_set(None).unwrap()), "row");
    s.discard_workout().unwrap();

    // A warm-up skipped, before anything else was done.
    s.start_workout(Some(id), 2).unwrap();
    let w = s.skip_part(Section::WarmUp, true).unwrap();
    s.select_set(set_of(&w, "press")).unwrap();
    let w = s.leave_done_set(None).unwrap();
    assert_eq!(current(&w), "press");
    assert!(w.exercises[0].skipped);
    // With nothing left to do, one stays.
    for e in ["press", "row", "doorway"] {
        tick(&mut s, e);
    }
    s.select_set(press_of(&s)).unwrap();
    assert_eq!(current(&s.leave_done_set(None).unwrap()), "press");
}

fn press_of(s: &Store) -> i64 {
    set_of(&running(s), "press")
}

#[test]
fn bringing_back_what_comes_later_keeps_the_set_in_hand() {
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), 1).unwrap();
    s.skip_part(Section::Stretch, true).unwrap();
    tick(&mut s, "press");
    let w = s.skip_part(Section::Stretch, false).unwrap();
    assert_eq!(current(&w), "row");
}

#[test]
fn what_is_skipped_is_saved_and_its_rest_ends() {
    let mut s = store();
    let id = s
        .save_routine(routine(
            "Rested",
            vec![
                item("press", vec![plan(kg(20, 10))]),
                RoutineExercise {
                    section: Section::Stretch,
                    ..item(
                        "doorway",
                        vec![
                            PlannedSet {
                                rest_s: 90,
                                ..timed(30)
                            };
                            2
                        ],
                    )
                },
            ],
        ))
        .unwrap();
    let w = s.start_workout(Some(id), 1).unwrap();
    // The later set first, so the set in hand is one that stays.
    let w = s.complete_set(w.exercises[1].sets[1].id, 5).unwrap();
    assert!(w.rest.is_some());
    let w = s.skip_part(Section::Stretch, true).unwrap();
    assert_eq!(w.rest, None);
    let read = s.active_workout().unwrap().unwrap();
    assert!(read.exercises[1].skipped);
    assert_eq!(read.rest, None);
}

#[test]
fn a_routine_that_is_not_saved_is_put_in_the_order_of_its_parts() {
    let mut s = store();
    let mixed = routine(
        "Theirs",
        vec![
            stretch("doorway", timed(30)),
            item("press", vec![plan(kg(20, 10))]),
            warm("treadmill", timed(300)),
        ],
    );
    let w = s.start_unsaved(mixed, 1).unwrap();
    assert_eq!(ids(&w), ["treadmill", "press", "doorway"]);
}

#[test]
fn only_a_warm_up_or_a_stretch_does_not_do_the_day() {
    const DAY: i64 = 86_400_000;
    const MONDAY: i64 = 1_798_416_000_000;
    let starts: Vec<i64> = (0..8).map(|i| MONDAY + i * DAY).collect();
    let dates: Vec<String> = (1..8).map(|d| format!("2027-03-{d:02}")).collect();
    let mut s = store();
    let id = full(&mut s);
    let days = vec![Some(id), None, Some(id), None, None, None, None];
    let week = Week {
        id: 0,
        name: "W".into(),
        days,
        active: false,
    };
    let week = s.save_week(week, dates[0].clone()).unwrap();
    s.use_week(week, dates[0].clone()).unwrap();
    for (start, part) in [(MONDAY, "treadmill"), (MONDAY + DAY, "doorway")] {
        s.start_workout(Some(id), start).unwrap();
        tick(&mut s, part);
        s.finish_workout("Push".into(), String::new(), start + 10, false)
            .unwrap();
    }
    let view = s.week_view(starts.clone(), dates.clone(), 2).unwrap();
    assert!(view[0].missed && !view[0].planned_done);
    assert_eq!((view[0].done_workout, view[1].done_workout), (None, None));
    assert_eq!(s.weeks_in_a_row(vec![MONDAY]).unwrap(), 0);
    // It is in the history all the same.
    assert_eq!(s.workouts(None, 10).unwrap().len(), 2);

    // Training on Tuesday makes Monday up, and counts.
    s.start_workout(Some(id), MONDAY + DAY + 100).unwrap();
    tick(&mut s, "press");
    s.finish_workout("Push".into(), String::new(), MONDAY + DAY + 200, false)
        .unwrap();
    let view = s.week_view(starts, dates, 2).unwrap();
    assert!(view[0].made_up);
    assert!(view[1].done_workout.is_some());
    assert_eq!(s.weeks_in_a_row(vec![MONDAY]).unwrap(), 1);
}

#[test]
fn the_csv_says_which_part_each_set_belongs_to() {
    let mut s = store();
    let id = full(&mut s);
    s.start_workout(Some(id), 1_000).unwrap();
    finish_all(&mut s, 2_000);
    let csv = s.write_csv().unwrap();
    let parts: Vec<&str> = csv
        .lines()
        .map(|line| line.rsplit(',').next().unwrap())
        .collect();
    assert_eq!(parts, ["part", "warm-up", "workout", "workout", "stretch"]);
}

const MONDAY: i64 = 1_798_416_000_000;

/// Starts `id` on Monday, ticks these exercises, finishes, and says how many weeks in a row that is.
fn weeks_after(s: &mut Store, id: i64, ticked: &[&str]) -> u32 {
    s.start_workout(Some(id), MONDAY).unwrap();
    for e in ticked {
        tick(s, e);
    }
    s.finish_workout("x".into(), String::new(), MONDAY + 10, false)
        .unwrap();
    s.weeks_in_a_row(vec![MONDAY]).unwrap()
}

#[test]
fn a_routine_with_no_workout_part_is_done_by_any_set_of_it() {
    const DAY: i64 = 86_400_000;
    let starts: Vec<i64> = (0..8).map(|i| MONDAY + i * DAY).collect();
    let dates: Vec<String> = (1..8).map(|d| format!("2027-03-{d:02}")).collect();
    let mut s = store();
    let id = s
        .save_routine(routine(
            "Loosen up",
            vec![stretch("doorway", timed(30)), warm("treadmill", timed(60))],
        ))
        .unwrap();
    s.set_date(dates[0].clone(), Some(id)).unwrap();
    assert_eq!(weeks_after(&mut s, id, &["doorway"]), 1);
    let view = s.week_view(starts.clone(), dates.clone(), 0).unwrap();
    assert!(view[0].planned_done && view[0].done_workout.is_some());

    // Also after a restore, which keeps no plan, and done again.
    let backup = s.write_backup(MONDAY + 20).unwrap();
    let mut other = store();
    other.restore_backup(&backup).unwrap();
    assert_eq!(other.weeks_in_a_row(vec![MONDAY]).unwrap(), 1);
    let old = other.workouts(None, 1).unwrap()[0].id;
    other.repeat_workout(old, MONDAY + 7 * DAY).unwrap();
    tick(&mut other, "doorway");
    other
        .finish_workout("x".into(), String::new(), MONDAY + 7 * DAY + 1, false)
        .unwrap();
    let weeks = vec![MONDAY + 7 * DAY, MONDAY];
    assert_eq!(other.weeks_in_a_row(weeks).unwrap(), 2);
}

#[test]
fn a_warm_up_alone_stays_not_done_after_a_restore_and_done_again() {
    let mut s = store();
    let id = full(&mut s);
    assert_eq!(weeks_after(&mut s, id, &["treadmill"]), 0);
    let backup = s.write_backup(MONDAY + 20).unwrap();
    let mut other = store();
    other.restore_backup(&backup).unwrap();
    assert_eq!(other.weeks_in_a_row(vec![MONDAY]).unwrap(), 0);
    let old = other.workouts(None, 1).unwrap()[0].id;
    assert_eq!(ids(&other.workout(old).unwrap()), ["treadmill"]);
    other.repeat_workout(old, MONDAY + 30).unwrap();
    tick(&mut other, "treadmill");
    other
        .finish_workout("x".into(), String::new(), MONDAY + 40, false)
        .unwrap();
    assert_eq!(other.weeks_in_a_row(vec![MONDAY]).unwrap(), 0);
}

#[test]
fn a_workout_in_a_list_says_whether_it_counts() {
    let mut s = store();
    let id = full(&mut s);
    weeks_after(&mut s, id, &["treadmill"]);
    assert!(!s.workouts(None, 1).unwrap()[0].counts);
    let between = s.workouts_between(i64::MIN, i64::MAX).unwrap();
    assert!(!between[0].counts);
}

#[test]
fn a_warm_up_set_of_a_lift_alone_does_not_count() {
    const DAY: i64 = 86_400_000;
    let starts: Vec<i64> = (0..8).map(|i| MONDAY + i * DAY).collect();
    let dates: Vec<String> = (1..8).map(|d| format!("2027-03-{d:02}")).collect();
    let mut s = store();
    let warm_up = PlannedSet {
        set_type: SetType::WarmUp,
        ..plan(kg(4, 10))
    };
    let id = s
        .save_routine(routine(
            "Push",
            vec![item("press", vec![warm_up, plan(kg(40, 8))])],
        ))
        .unwrap();
    s.set_date(dates[0].clone(), Some(id)).unwrap();
    assert_eq!(weeks_after(&mut s, id, &["press"]), 0);
    assert!(!s.workouts(None, 1).unwrap()[0].counts);
    let view = s.week_view(starts, dates, 0).unwrap();
    assert!(!view[0].planned_done && view[0].done_workout.is_none());
}

#[test]
fn what_is_kept_to_say_nothing_was_trained_never_shows() {
    let mut s = store();
    let id = full(&mut s);
    assert_eq!(weeks_after(&mut s, id, &["treadmill"]), 0);
    let done = s.workouts(None, 1).unwrap().remove(0);
    assert_eq!(done.exercise_ids, ["treadmill"]);
    let past = s.workout(done.id).unwrap();
    assert_eq!(ids(&past), ["treadmill"]);
    // Editing it does not turn it into training.
    s.edit_workout(past).unwrap();
    assert_eq!(s.weeks_in_a_row(vec![MONDAY]).unwrap(), 0);
    assert_eq!(
        ids(&s.repeat_workout(done.id, MONDAY + 30).unwrap()),
        ["treadmill"]
    );
    assert_eq!(s.running_rows().unwrap().len(), 1);
}

#[test]
fn taking_the_training_out_of_a_past_workout_takes_the_day_with_it() {
    let mut s = store();
    let id = full(&mut s);
    assert_eq!(weeks_after(&mut s, id, &["treadmill", "press"]), 1);
    let mut past = s.workout(s.workouts(None, 1).unwrap()[0].id).unwrap();
    past.exercises.retain(|e| e.section != Section::Workout);
    s.edit_workout(past).unwrap();
    assert_eq!(s.weeks_in_a_row(vec![MONDAY]).unwrap(), 0);
}
