//! Every core call, one at a time on a single open store. No rules live here.
use std::sync::{Mutex, PoisonError};

use anyhow::Context;
pub use fit_core::model::*;
use fit_core::{coach_book::Book, Result, Store};

static STORE: Mutex<Option<Store>> = Mutex::new(None);

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Opens the data file. Opening it again replaces the old connection.
pub fn open_store(path: String) -> Result<()> {
    let mut store = STORE.lock().unwrap_or_else(PoisonError::into_inner);
    *store = Some(Store::open(&path)?);
    Ok(())
}

/// Opens the data file unless it is open: for what runs beside the pages, or without them.
pub fn open_store_if_closed(path: String) -> Result<()> {
    let mut store = STORE.lock().unwrap_or_else(PoisonError::into_inner);
    if store.is_none() {
        *store = Some(Store::open(&path)?);
    }
    Ok(())
}

/// A panic mid-call rolls its transaction back, so the store stays usable afterwards.
fn with<T>(call: impl FnOnce(&mut Store) -> Result<T>) -> Result<T> {
    let mut store = STORE.lock().unwrap_or_else(PoisonError::into_inner);
    call(store.as_mut().context("The data file is not open")?)
}

pub fn sync_catalog(catalog_json: String, kinds_json: String, common_json: String) -> Result<()> {
    with(|s| s.sync_catalog(&catalog_json, &kinds_json, &common_json))
}

pub fn exercises(search: String, group: Option<String>) -> Result<Vec<Exercise>> {
    with(|s| s.exercises(&search, group.as_deref()))
}

pub fn recent_exercise_ids(limit: u32) -> Result<Vec<String>> {
    with(|s| s.recent_exercise_ids(limit))
}

pub fn exercise(id: String) -> Result<Exercise> {
    with(|s| s.exercise(&id))
}

pub fn create_exercise(new: NewExercise) -> Result<Exercise> {
    with(|s| s.create_exercise(new))
}

pub fn delete_exercise(id: String) -> Result<()> {
    with(|s| s.delete_exercise(&id))
}

/// Drops the exercises of someone's plan that were only noted while reading it.
pub fn forget_unseen(ids: Vec<String>) -> Result<()> {
    with(|s| s.forget_unseen(&ids))
}

pub fn routines() -> Result<Vec<Routine>> {
    with(|s| s.routines())
}

pub fn save_routine(routine: Routine) -> Result<i64> {
    with(|s| s.save_routine(routine))
}

pub fn duplicate_routine(id: i64) -> Result<i64> {
    with(|s| s.duplicate_routine(id))
}

pub fn delete_routine(id: i64) -> Result<()> {
    with(|s| s.delete_routine(id))
}

pub fn move_routine(id: i64, to_index: u32) -> Result<()> {
    with(|s| s.move_routine(id, to_index as usize))
}

pub fn start_workout(routine_id: Option<i64>, now_ms: i64) -> Result<Workout> {
    with(|s| s.start_workout(routine_id, now_ms))
}

/// The same with less to lift, for a day after a break.
pub fn start_lighter(routine_id: i64, now_ms: i64) -> Result<Workout> {
    with(|s| s.start_lighter(routine_id, now_ms))
}

/// Only the first exercises of the routine, for today.
pub fn start_shorter(routine_id: i64, lighter: bool, now_ms: i64) -> Result<Workout> {
    with(|s| s.start_shorter(routine_id, lighter, now_ms))
}

/// The weight each exercise of the workout part would be offered, with nothing started.
pub fn offered_weights(routine_id: i64, lighter: bool) -> Result<Vec<Option<i64>>> {
    with(|s| s.offered_weights(routine_id, lighter))
}

/// A workout of a routine that is not saved.
pub fn start_unsaved(routine: Routine, now_ms: i64) -> Result<Workout> {
    with(|s| s.start_unsaved(routine, now_ms))
}

/// A new workout with the exercises and sets of a finished one.
pub fn repeat_workout(workout_id: i64, now_ms: i64) -> Result<Workout> {
    with(|s| s.repeat_workout(workout_id, now_ms))
}

pub fn active_workout() -> Result<Option<Workout>> {
    with(|s| s.active_workout())
}

/// What was planned in each row of the running workout.
pub fn running_rows() -> Result<Vec<RunningRow>> {
    with(|s| s.running_rows())
}

pub fn set_values(set_id: i64, values: Values) -> Result<Workout> {
    with(|s| s.set_values(set_id, values))
}

pub fn complete_set(set_id: i64, now_ms: i64) -> Result<Workout> {
    with(|s| s.complete_set(set_id, now_ms))
}

pub fn first_feel(workout_exercise_id: i64, feel: Feel) -> Result<Workout> {
    with(|s| s.first_feel(workout_exercise_id, feel))
}

pub fn undo_set(set_id: i64) -> Result<Workout> {
    with(|s| s.undo_set(set_id))
}

pub fn select_set(set_id: i64) -> Result<Workout> {
    with(|s| s.select_set(set_id))
}

pub fn add_set(workout_exercise_id: i64) -> Result<Workout> {
    with(|s| s.add_set(workout_exercise_id))
}

pub fn remove_set(set_id: i64) -> Result<Workout> {
    with(|s| s.remove_set(set_id))
}

pub fn change_rest(delta_s: i64, now_ms: i64) -> Result<Workout> {
    with(|s| s.change_rest(delta_s, now_ms))
}

pub fn clear_note(workout_exercise_id: i64) -> Result<Workout> {
    with(|s| s.clear_note(workout_exercise_id))
}

pub fn skip_rest() -> Result<Workout> {
    with(|s| s.skip_rest())
}

pub fn start_hold(set_id: i64, second_side: bool, now_ms: i64) -> Result<Workout> {
    with(|s| s.start_hold(set_id, second_side, now_ms))
}

pub fn stop_hold() -> Result<Workout> {
    with(|s| s.stop_hold())
}

/// What can be done without the machine, bench, rack or cable of an exercise in the running workout.
pub fn swaps_without(workout_exercise_id: i64) -> Result<Vec<Exercise>> {
    with(|s| s.swaps_without(workout_exercise_id))
}

pub fn set_note(workout_exercise_id: i64, note: String) -> Result<Workout> {
    with(|s| s.set_note(workout_exercise_id, note))
}

pub fn leave_done_set(back: Option<i64>) -> Result<Workout> {
    with(|s| s.leave_done_set(back))
}

pub fn add_exercises(exercise_ids: Vec<String>) -> Result<Workout> {
    with(|s| s.add_exercises(exercise_ids))
}

pub fn remove_exercise(workout_exercise_id: i64) -> Result<Workout> {
    with(|s| s.remove_exercise(workout_exercise_id))
}

/// Leaves the warm-up or the stretch out for today, or brings it back.
pub fn skip_part(section: Section, skipped: bool) -> Result<Workout> {
    with(|s| s.skip_part(section, skipped))
}

pub fn skip_exercise(workout_exercise_id: i64, skipped: bool) -> Result<Workout> {
    with(|s| s.skip_exercise(workout_exercise_id, skipped))
}

pub fn move_exercise(workout_exercise_id: i64, to_index: u32) -> Result<Workout> {
    with(|s| s.move_exercise(workout_exercise_id, to_index as usize))
}

pub fn replace_exercise(workout_exercise_id: i64, exercise_id: String) -> Result<Workout> {
    with(|s| s.replace_exercise(workout_exercise_id, exercise_id))
}

pub fn swap_exercise(workout_exercise_id: i64, exercise_id: String) -> Result<Workout> {
    with(|s| s.swap_exercise(workout_exercise_id, exercise_id))
}

pub fn finish_check() -> Result<FinishCheck> {
    with(|s| s.finish_check())
}

pub fn finish_workout(
    name: String,
    notes: String,
    ended_ms: i64,
    update_routine: bool,
) -> Result<i64> {
    with(|s| s.finish_workout(name, notes, ended_ms, update_routine))
}

pub fn discard_workout() -> Result<()> {
    with(|s| s.discard_workout())
}

/// Give both `before_ms` and `before_id` of the last one seen, or neither.
pub fn workouts(
    before_ms: Option<i64>,
    before_id: Option<i64>,
    limit: i64,
) -> Result<Vec<WorkoutSummary>> {
    with(|s| s.workouts(before_ms.zip(before_id), limit))
}

pub fn workouts_between(from_ms: i64, to_ms: i64) -> Result<Vec<WorkoutSummary>> {
    with(|s| s.workouts_between(from_ms, to_ms))
}

pub fn workout(id: i64) -> Result<Workout> {
    with(|s| s.workout(id))
}

pub fn edit_workout(workout: Workout) -> Result<()> {
    with(|s| s.edit_workout(workout))
}

pub fn meets(account: String) -> Result<Vec<String>> {
    with(|s| s.meets(&account))
}

pub fn meet_save(account: String, id: String, meet: String) -> Result<()> {
    with(|s| s.meet_save(&account, &id, &meet))
}

pub fn meet_remove(account: String, id: String) -> Result<()> {
    with(|s| s.meet_remove(&account, &id))
}

pub fn meets_clear() -> Result<()> {
    with(|s| s.meets_clear())
}

pub fn set_workout_people(id: i64, people: Vec<WorkoutPerson>) -> Result<()> {
    with(|s| s.set_workout_people(id, &people))
}

pub fn workout_people(id: i64) -> Result<Vec<WorkoutPerson>> {
    with(|s| s.workout_people(id))
}

/// Who was trained with from `from_ms` up to `to_ms`, whoever was there most often first.
pub fn people_between(from_ms: i64, to_ms: i64) -> Result<Vec<WorkoutPerson>> {
    with(|s| s.people_between(from_ms, to_ms))
}

pub fn delete_workout(id: i64) -> Result<()> {
    with(|s| s.delete_workout(id))
}

/// The one set that "last time" means: the first working set of the latest workout with one.
pub fn last_working_set(exercise_id: String) -> Result<Option<Values>> {
    with(|s| s.last_working_set(&exercise_id))
}

/// Newest first. Give both `before_ms` and `before_id` of the last one seen, or neither.
/// With `work_only`, nothing that was done to warm up or to stretch.
pub fn exercise_history(
    exercise_id: String,
    before_ms: Option<i64>,
    before_id: Option<i64>,
    limit: i64,
    work_only: Option<bool>,
) -> Result<Vec<ExerciseSession>> {
    let after = before_ms.zip(before_id);
    with(|s| match work_only {
        Some(true) => s.work_history(&exercise_id, after, limit),
        _ => s.exercise_history(&exercise_id, after, limit),
    })
}

/// The best of each kind of record this exercise has.
pub fn exercise_records(id: String) -> Result<Vec<ExerciseRecord>> {
    with(|s| s.exercise_records(&id))
}

/// The most weight done for each number of times.
pub fn records_by_times(id: String) -> Result<Vec<ExerciseRecord>> {
    with(|s| s.records_by_times(&id))
}

/// One point for each workout with this exercise since `from_ms`, oldest first.
pub fn exercise_progress(id: String, from_ms: i64) -> Result<Vec<ProgressPoint>> {
    with(|s| s.exercise_progress(&id, from_ms))
}

/// The exercises done in most workouts since `from_ms`.
pub fn most_done(from_ms: i64, limit: i64) -> Result<Vec<DoneExercise>> {
    with(|s| s.most_done(from_ms, limit))
}

/// Done sets without warm-ups for each main muscle, in workouts started in `[from_ms, to_ms)`.
pub fn muscle_sets(from_ms: i64, to_ms: i64) -> Result<Vec<MuscleSets>> {
    with(|s| s.muscle_sets(from_ms, to_ms))
}

pub fn same_as_last(id: i64) -> Result<Option<LastSame>> {
    with(|s| s.same_as_last(id))
}

pub fn going(week_starts_ms: Vec<i64>) -> Result<Going> {
    with(|s| s.going(week_starts_ms))
}

pub fn totals(from_ms: i64, to_ms: i64) -> Result<Totals> {
    with(|s| s.totals(from_ms, to_ms))
}

pub fn planned_sets(
    day_starts_ms: Vec<i64>,
    dates: Vec<String>,
    today: u8,
) -> Result<Vec<GroupSets>> {
    with(|s| s.planned_sets(day_starts_ms, dates, today))
}

pub fn exercise_sets(from_ms: i64, to_ms: i64) -> Result<Vec<ExerciseSets>> {
    with(|s| s.exercise_sets(from_ms, to_ms))
}

pub fn bests(from_ms: i64, to_ms: i64) -> Result<Vec<DayBest>> {
    with(|s| s.bests(from_ms, to_ms))
}

pub fn stuck(exercise_id: String, now_ms: i64) -> Result<Option<Stuck>> {
    with(|s| s.stuck(&exercise_id, now_ms))
}

pub fn next_weight(exercise_id: String) -> Result<Option<i64>> {
    with(|s| s.next_weight(&exercise_id))
}

pub fn rest_taken(exercise_id: String) -> Result<Option<i64>> {
    with(|s| s.rest_taken(&exercise_id))
}

pub fn rests_of(workout_id: i64) -> Result<Vec<RowRest>> {
    with(|s| s.rests_of(workout_id))
}

pub fn add_body_weight(grams: i64, at_ms: i64) -> Result<i64> {
    with(|s| s.add_body_weight(grams, at_ms))
}

pub fn change_body_weight(weight: BodyWeight) -> Result<()> {
    with(|s| s.change_body_weight(weight))
}

pub fn delete_body_weight(id: i64) -> Result<()> {
    with(|s| s.delete_body_weight(id))
}

/// Those measured in `[from_ms, to_ms)`, oldest first.
pub fn body_weights(from_ms: i64, to_ms: i64) -> Result<Vec<BodyWeight>> {
    with(|s| s.body_weights(from_ms, to_ms))
}

/// Everything the person has, as the text of a backup file (docs/backup-format.md).
pub fn write_backup(now_ms: i64) -> Result<String> {
    with(|s| s.write_backup(now_ms))
}

/// Checks a backup file and says what it holds. Nothing changes.
pub fn look_at_backup(json: String) -> Result<BackupSummary> {
    with(|s| s.look_at_backup(&json))
}

/// Replaces everything with what the backup holds, or changes nothing.
pub fn restore_backup(json: String) -> Result<()> {
    with(|s| s.restore_backup(&json))
}

/// One row for each done set, for spreadsheets.
pub fn write_csv() -> Result<String> {
    with(|s| s.write_csv())
}

pub fn settings() -> Result<Settings> {
    with(|s| s.settings())
}

/// Saves them and gives back what was saved, which may be less.
pub fn save_settings(settings: Settings) -> Result<Settings> {
    with(|s| s.save_settings(settings))
}

/// The weight one step above or below, for plus and minus. It asks nothing of the store.
#[flutter_rust_bridge::frb(sync)]
pub fn stepped_weight(grams: i64, pounds: bool, chosen: Option<i64>, up: bool) -> i64 {
    fit_core::stepped_weight(grams, pounds, chosen, up)
}

/// The plates for each side of the bar, heaviest first. None where they do not make the weight.
#[flutter_rust_bridge::frb(sync)]
pub fn plates(total_grams: i64, settings: Settings) -> Option<Vec<i64>> {
    fit_core::plates(
        total_grams,
        fit_core::bar_weight(&settings),
        settings.pounds,
    )
}

/// What the empty bar weighs: the one chosen, or the usual one.
#[flutter_rust_bridge::frb(sync)]
pub fn bar_weight(settings: Settings) -> i64 {
    fit_core::bar_weight(&settings)
}

/// The settings, starting with these units if none were ever saved.
pub fn first_settings(pounds: bool, miles: bool) -> Result<Settings> {
    with(|s| s.first_settings(pounds, miles))
}

/// Checks a plan file and shows what it holds. Nothing is saved.
pub fn read_plan(json: String) -> Result<Plan> {
    with(|s| s.read_plan(&json))
}

/// The text of a plan file with these routines, without their weights.
pub fn write_plan(plan: Plan) -> Result<String> {
    with(|s| s.write_plan(plan))
}

/// The saved routine with this name, these exercises and sets, added if there is none.
pub fn keep_routine(routine: Routine) -> Result<i64> {
    with(|s| s.keep_routine(routine))
}

/// The saved routine [`keep_routine`] would give back for this one.
pub fn saved_routine(routine: Routine) -> Result<Option<i64>> {
    with(|s| s.saved_routine(&routine))
}

/// A week of the saved routines, spread over it. Nothing is saved.
pub fn suggest_week() -> Result<Week> {
    with(|s| s.suggest_week())
}

/// Every saved week, the active one marked.
pub fn weeks() -> Result<Vec<Week>> {
    with(|s| s.weeks())
}

/// Adds (id 0) or changes a week. It does not become active. Changing the days of the active week
/// counts missed days from `today_date` on.
pub fn save_week(week: Week, today_date: String) -> Result<i64> {
    with(|s| s.save_week(week, today_date))
}

/// Saves a changed week and hands back what that took away, to give to [`undo_week`].
pub fn change_week(week: Week, today_date: String) -> Result<Option<Removed>> {
    with(|s| s.change_week(week, today_date))
}

/// Takes back the change from `before` to `after`. False when something newer stands there.
pub fn undo_week(
    before: Week,
    after: Week,
    removed: Option<Removed>,
    today_date: String,
) -> Result<bool> {
    with(|s| s.undo_week(before, after, removed, today_date))
}

/// Takes a copy just added out again, if nothing was done with it.
pub fn drop_unused_routine(routine: Routine) -> Result<()> {
    with(|s| s.drop_unused_routine(routine))
}

/// Makes a week the active one. `today_date` is the local date as `YYYY-MM-DD`.
pub fn use_week(id: i64, today_date: String) -> Result<()> {
    with(|s| s.use_week(id, today_date))
}

/// Its routines stay.
pub fn delete_week(id: i64) -> Result<()> {
    with(|s| s.delete_week(id))
}

/// Adds the routines of a plan and makes them the active week. `days` are indexes into `routines`
/// and `week` the seven dates of this calendar week.
pub fn use_plan_week(
    name: String,
    routines: Vec<Routine>,
    days: Vec<Option<u32>>,
    week: Vec<String>,
    today_date: String,
) -> Result<i64> {
    with(|s| s.use_plan_week(name, routines, days, week, today_date))
}

/// The same without making it the active week.
pub fn save_plan_week(name: String, routines: Vec<Routine>, days: Vec<Option<u32>>) -> Result<i64> {
    with(|s| s.save_plan_week(name, routines, days))
}

/// One calendar week with what Today shows of it. Takes what `week_view` takes and the seven dates
/// of the week after. `today` is the day shown, and `now` the date it really is.
pub fn week_overview(
    day_starts_ms: Vec<i64>,
    dates: Vec<String>,
    next_dates: Vec<String>,
    today: u8,
    now: String,
) -> Result<WeekOverview> {
    with(|s| s.week_overview_seen(day_starts_ms, dates, next_dates, today, now))
}

/// One calendar week, Monday first: eight local day starts, seven local dates and today's place.
pub fn week_view(day_starts_ms: Vec<i64>, dates: Vec<String>, today: u8) -> Result<Vec<DayPlan>> {
    with(|s| s.week_view(day_starts_ms, dates, today))
}

/// The part of the body this week is behind on, if a week is in use. Takes what `week_view` takes.
pub fn low_group(
    day_starts_ms: Vec<i64>,
    dates: Vec<String>,
    today: u8,
) -> Result<Option<LowGroup>> {
    with(|s| s.low_group(day_starts_ms, dates, today))
}

/// Changes one date only. No routine is rest.
pub fn set_date(date: String, routine_id: Option<i64>) -> Result<()> {
    with(|s| s.set_date(date, routine_id))
}

/// The same for several dates at once: all or nothing.
pub fn set_dates(changes: Vec<DateChange>) -> Result<()> {
    with(|s| s.set_dates(changes))
}

/// Back to what the week says.
pub fn clear_date(date: String) -> Result<()> {
    with(|s| s.clear_date(date))
}

/// Takes back the dates the app made for a start still to come. `today` is the real date.
pub fn forget_dates_ahead(today: String) -> Result<()> {
    with(|s| s.forget_dates_ahead(today))
}

/// `week_starts_ms` are local week starts, this week first.
pub fn weeks_in_a_row(week_starts_ms: Vec<i64>) -> Result<u32> {
    with(|s| s.weeks_in_a_row(week_starts_ms))
}

pub fn outbox_add(change: Outgoing) -> Result<Outgoing> {
    with(|s| s.outbox_add(change))
}

pub fn outbox(account: String) -> Result<Vec<Outgoing>> {
    with(|s| s.outbox(&account))
}

pub fn outbox_attempt(id: i64) -> Result<()> {
    with(|s| s.outbox_attempt(id))
}

pub fn outbox_fail(id: i64, reason: String) -> Result<()> {
    with(|s| s.outbox_fail(id, &reason))
}

pub fn outbox_remove(id: i64) -> Result<()> {
    with(|s| s.outbox_remove(id))
}

pub fn outbox_clear() -> Result<()> {
    with(|s| s.outbox_clear())
}

pub fn published(account: String, week: bool, id: i64) -> Result<Option<String>> {
    with(|s| s.published(&account, week, id))
}

pub fn publish_id(account: String, week: bool, id: i64) -> Result<String> {
    with(|s| s.publish_id(&account, week, id))
}

pub fn unpublished(plan_id: String) -> Result<()> {
    with(|s| s.unpublished(&plan_id))
}

pub fn counted(account: String, plan_id: String) -> Result<bool> {
    with(|s| s.counted(&account, &plan_id))
}

pub fn set_counted(account: String, plan_id: String, counted: bool) -> Result<()> {
    with(|s| s.set_counted(&account, &plan_id, counted))
}

// Personal training. The client's side is in the data file; what a trainer holds of others is in a
// file of its own, and is looked at through a store in memory.

static BOOK: Mutex<Option<Book>> = Mutex::new(None);
/// The store of the client last looked at, until anything of the book changes.
static VIEW: Mutex<Option<(String, Store)>> = Mutex::new(None);

fn book<T>(call: impl FnOnce(&mut Book) -> Result<T>) -> Result<T> {
    let mut book = BOOK.lock().unwrap_or_else(PoisonError::into_inner);
    call(book.as_mut().context("The file of clients is not open")?)
}

fn changed() {
    *VIEW.lock().unwrap_or_else(PoisonError::into_inner) = None;
}

/// A change of what is held of clients. What was built from it is built anew.
fn write<T>(call: impl FnOnce(&mut Book) -> Result<T>) -> Result<T> {
    let done = book(call);
    changed();
    done
}

fn view<T>(account: &str, relation: &str, call: impl FnOnce(&mut Store) -> Result<T>) -> Result<T> {
    let mut view = VIEW.lock().unwrap_or_else(PoisonError::into_inner);
    let key = format!("{account}/{relation}");
    if view.as_ref().is_none_or(|(k, _)| *k != key) {
        *view = Some((key, with(|own| book(|b| b.view(own, account, relation)))?));
    }
    call(&mut view.as_mut().context("That client is gone")?.1)
}

pub fn open_book(path: String) -> Result<()> {
    let opened = Book::open(&path)?;
    *BOOK.lock().unwrap_or_else(PoisonError::into_inner) = Some(opened);
    changed();
    Ok(())
}

pub fn coach_reset() -> Result<()> {
    with(|s| s.coach_reset())
}

/// Erases the trainer and the clients held for anyone but the one signed in.
pub fn coach_keep_only(account: String) -> Result<()> {
    write(|b| b.keep_only(&account))?;
    with(|s| s.coach_keep_only(&account))
}

pub fn coach_mine_set(account: String, mine: String) -> Result<()> {
    with(|s| s.coach_mine_set(&account, &mine))
}

pub fn coach_mine(account: String) -> Result<Option<CoachMine>> {
    with(|s| s.coach_mine(&account))
}

pub fn coach_compose(
    account: String,
    today: String,
    week_of: String,
    now_ms: i64,
    new_week: bool,
) -> Result<Option<String>> {
    with(|s| s.coach_compose(&account, &today, &week_of, now_ms, new_week))
}

pub fn coach_apply(
    account: String,
    request: Option<String>,
    answer: String,
    today: String,
    now_ms: i64,
) -> Result<bool> {
    with(|s| s.coach_apply(&account, request.as_deref(), &answer, &today, now_ms))
}

pub fn coach_changes(account: String, today: String) -> Result<Vec<CoachChange>> {
    with(|s| s.coach_changes(&account, &today))
}

pub fn coach_seen(key: String, version: i64) -> Result<()> {
    with(|s| s.coach_seen(&key, version))
}

pub fn coach_ask(key: String, ask: bool, version: i64) -> Result<bool> {
    with(|s| s.coach_ask(&key, ask, version))
}

pub fn book_wipe() -> Result<bool> {
    write(|b| b.wipe())
}

pub fn book_save_clients(account: String, pages: Vec<String>) -> Result<()> {
    write(|b| b.save_clients(&account, &pages))
}

pub fn book_clients(account: String) -> Result<Vec<CoachClient>> {
    book(|b| b.clients(&account))
}

pub fn book_forget(account: String, relation: String) -> Result<()> {
    write(|b| b.forget(&account, &relation))
}

/// What to read the training since, and the workouts after.
pub fn book_cursors(account: String, relation: String) -> Result<(i64, i64)> {
    book(|b| b.cursors(&account, &relation))
}

pub fn book_weight(account: String, relation: String) -> Result<Option<CoachWeight>> {
    book(|b| b.weight(&account, &relation))
}

pub fn book_apply_training(
    account: String,
    relation: String,
    request: Option<String>,
    answer: String,
) -> Result<()> {
    write(|b| b.apply_training(&account, &relation, request.as_deref(), &answer))
}

pub fn book_apply_log(account: String, relation: String, answer: String) -> Result<bool> {
    write(|b| b.apply_log(&account, &relation, &answer))
}

pub fn book_waiting(account: String, relation: String, today: String) -> Result<CoachWaiting> {
    book(|b| b.waiting(&account, &relation, &today))
}

pub fn book_compose(account: String, relation: String) -> Result<Option<String>> {
    book(|b| b.compose(&account, &relation))
}

pub fn book_set_day(
    account: String,
    relation: String,
    day: u8,
    routine: Option<Routine>,
    today: String,
) -> Result<()> {
    let done = with(|own| book(|b| b.set_day(own, &account, &relation, day, routine, &today)));
    changed();
    done
}

pub fn book_swap(account: String, relation: String, a: u8, b: u8, today: String) -> Result<()> {
    let done = with(|own| book(|book| book.swap(own, &account, &relation, a, b, &today)));
    changed();
    done
}

/// `routine` is one of the client's, as [`view_week`] numbers them.
pub fn book_save_routine(account: String, relation: String, routine: Routine) -> Result<()> {
    let done = with(|own| book(|b| b.save_routine(own, &account, &relation, routine)));
    changed();
    done
}

pub fn book_give(account: String, relation: String, plan: Plan) -> Result<()> {
    let done = with(|own| book(|b| b.give(own, &account, &relation, plan)));
    changed();
    done
}

pub fn book_as_week(account: String, relation: String, date: String) -> Result<()> {
    write(|b| b.as_week(&account, &relation, &date))
}

pub fn book_answer(account: String, relation: String, key: String, give_back: bool) -> Result<()> {
    write(|b| b.answer(&account, &relation, &key, give_back))
}

/// As [`week_overview`], of a client.
pub fn view_week(
    account: String,
    relation: String,
    day_starts_ms: Vec<i64>,
    dates: Vec<String>,
    next_dates: Vec<String>,
    today: u8,
) -> Result<WeekOverview> {
    view(&account, &relation, |s| {
        s.week_overview(day_starts_ms, dates, next_dates, today)
    })
}

pub fn view_exercise(account: String, relation: String, id: String) -> Result<Exercise> {
    view(&account, &relation, |s| s.exercise(&id))
}

pub fn view_exercise_progress(
    account: String,
    relation: String,
    id: String,
    from_ms: i64,
) -> Result<Vec<ProgressPoint>> {
    view(&account, &relation, |s| s.exercise_progress(&id, from_ms))
}

pub fn view_exercise_records(
    account: String,
    relation: String,
    id: String,
) -> Result<Vec<ExerciseRecord>> {
    view(&account, &relation, |s| s.exercise_records(&id))
}

pub fn view_exercise_history(
    account: String,
    relation: String,
    exercise_id: String,
    before_ms: Option<i64>,
    before_id: Option<i64>,
    limit: i64,
) -> Result<Vec<ExerciseSession>> {
    view(&account, &relation, |s| {
        s.exercise_history(&exercise_id, before_ms.zip(before_id), limit)
    })
}

pub fn view_workouts(
    account: String,
    relation: String,
    before_ms: Option<i64>,
    before_id: Option<i64>,
    limit: i64,
) -> Result<Vec<WorkoutSummary>> {
    view(&account, &relation, |s| {
        s.workouts(before_ms.zip(before_id), limit)
    })
}

pub fn view_workout(account: String, relation: String, id: i64) -> Result<Workout> {
    view(&account, &relation, |s| s.workout(id))
}
