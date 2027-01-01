//! Plain data. Weight is in grams, distance in metres, time in seconds, instants in epoch milliseconds.
use std::collections::HashMap;

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Kind {
    WeightReps,
    BodyweightReps,
    BodyweightAdded,
    BodyweightAssisted,
    Duration,
    DistanceDuration,
}

impl Kind {
    /// Timed kinds are completed by a duration, all others by reps.
    pub fn is_timed(self) -> bool {
        matches!(self, Kind::Duration | Kind::DistanceDuration)
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MuscleShare {
    pub name: String,
    pub share: f64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Mistake {
    pub id: String,
    pub label: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Exercise {
    pub id: String,
    pub name: String,
    /// Filter labels. Empty means unknown; "No equipment" is explicit.
    pub equipment: Vec<String>,
    pub kind: Kind,
    pub muscles: Vec<MuscleShare>,
    pub mistakes: Vec<Mistake>,
    pub clip_id: Option<String>,
    pub custom: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct NewExercise {
    pub name: String,
    pub kind: Kind,
    pub muscle: String,
    pub clip_id: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SetType {
    Normal,
    WarmUp,
    Drop,
    Failure,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Values {
    pub weight_grams: Option<i64>,
    pub reps: Option<i64>,
    pub duration_s: Option<i64>,
    pub distance_m: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlannedSet {
    pub set_type: SetType,
    pub target: Values,
    pub reps_max: Option<i64>,
    /// 0 means no rest.
    pub rest_s: i64,
}

/// Which part of a session an exercise belongs to. Parts stand in this order, and only the
/// workout counts for sets, muscles and records. Not to be confused with [`SetType::WarmUp`], a
/// lighter set of a lifting exercise.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Section {
    WarmUp,
    #[default]
    Workout,
    Stretch,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RoutineExercise {
    pub exercise_id: String,
    #[serde(default)]
    pub section: Section,
    pub notes: String,
    pub sets: Vec<PlannedSet>,
    pub alternatives: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Routine {
    pub id: i64,
    pub name: String,
    pub exercises: Vec<RoutineExercise>,
}

/// Seven days from Monday, each a routine or rest. It repeats until it is changed.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Week {
    pub id: i64,
    pub name: String,
    /// Always 7 routine ids, Monday first. None is rest. In Dart, compare them with `listEquals`.
    pub days: Vec<Option<i64>>,
    /// At most one week is.
    pub active: bool,
}

/// One day of a calendar week: what is planned and what happened.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DayPlan {
    /// 0 is Monday.
    pub day: u8,
    /// `YYYY-MM-DD`, as the app gave it.
    pub date: String,
    /// None is rest.
    pub routine_id: Option<i64>,
    /// This date was changed, apart from the week.
    pub changed: bool,
    /// A finished workout that started on this day: the planned one if it was done, else any.
    pub done_workout: Option<i64>,
    /// The workout planned for this day was finished on it.
    pub planned_done: bool,
    /// Planned, before today, since the week is in use, not done and not made up later.
    pub missed: bool,
    /// Missed on its own day, and its routine was finished later that week.
    pub made_up: bool,
}

/// A finished workout, as the day it was done on shows it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DoneWorkout {
    /// 0 is Monday.
    pub day: u8,
    pub id: i64,
    pub name: String,
    pub started_ms: i64,
    pub ended_ms: i64,
    pub sets: i64,
    /// The movement of its first exercise.
    pub picture: Option<String>,
}

/// A day with a workout still ahead.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct NextDay {
    /// 0 is Monday.
    pub day: u8,
    pub routine_id: i64,
    /// False when it is a day of the week after.
    pub this_week: bool,
}

/// A date on which something else is to be done than the week says.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DateChange {
    pub date: String,
    /// None is rest.
    pub routine_id: Option<i64>,
}

/// What saving other days of the plan in use took away: since when it had been in use, and what the
/// app itself had put on dates, as when a first week begins with its first workout. Kept in memory,
/// to undo the change.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Removed {
    pub since: String,
    pub dates: Vec<AppDate>,
}

/// A date the app filled, and what stood on it: somebody may have changed it since.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AppDate {
    pub date: String,
    /// None is rest.
    pub routine_id: Option<i64>,
    pub app_routine_id: i64,
}

/// Everything the Today page shows of one calendar week.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WeekOverview {
    /// The week in use.
    pub week: Option<Week>,
    /// Monday first.
    pub days: Vec<DayPlan>,
    /// One for each day with a finished workout.
    pub done: Vec<DoneWorkout>,
    /// Those that the days, the week in use and the coming changes point at.
    pub routines: Vec<Routine>,
    /// For each day, the first one after it with a workout, up to a week ahead.
    pub next: Vec<Option<NextDay>>,
    /// The oldest missed day whose routine is still there.
    pub missed: Option<u8>,
    /// Every changed date after today, the soonest first.
    pub coming: Vec<DateChange>,
}

/// What a plan needs around you.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Place {
    Gym,
    Dumbbells,
    /// No equipment.
    None,
}

/// Routines meant to be done together, read from a plan file.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Plan {
    pub title: String,
    pub about: String,
    pub author: String,
    pub place: Place,
    pub days: i64,
    /// Seven entries, Monday first: the index of that day's routine, or None for rest. Empty only
    /// for a plan to be written without a week.
    pub week: Vec<Option<u32>>,
    pub routines: Vec<Routine>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorkoutSet {
    pub id: i64,
    pub set_type: SetType,
    pub values: Values,
    /// Same set last time; only filled for the active workout.
    pub previous: Option<Values>,
    pub rest_s: i64,
    pub done_at_ms: Option<i64>,
    /// What this set beat when it was done. Worked out from history, never stored.
    pub records: Vec<RecordKind>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WorkoutExercise {
    pub id: i64,
    pub exercise: Exercise,
    pub section: Section,
    /// Left out for today. It asks for nothing more, and doing a set of it brings it back.
    pub skipped: bool,
    pub notes: String,
    /// What the person wrote on it the last time they did it. Only for the running workout, and
    /// not once they have written one today. Never stored: it is read from that workout.
    pub last_note: Option<String>,
    pub sets: Vec<WorkoutSet>,
    pub alternatives: Vec<String>,
    /// Why the running workout offers more than last time. None when it does not.
    pub step_up: Option<StepUp>,
    /// The first set of an exercise never done before is done and a next one waits: the moment to
    /// ask how it felt. Never stored.
    pub ask_feel: bool,
}

/// How the first set of a new exercise felt.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Feel {
    TooLight,
    AboutRight,
    TooHeavy,
}

/// Every working set last time reached the top of its range, so the next weight is due.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StepUp {
    pub last_weight_grams: i64,
    /// Of each working set of last time.
    pub last_reps: Vec<i64>,
    /// Added to the weight; negative where the weight is help.
    pub step_grams: i64,
}

/// A row of the running workout as a team sees it: what was planned there, however it was swapped.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RunningRow {
    /// [`WorkoutExercise::id`].
    pub id: i64,
    pub planned: String,
    /// Rows with the same one stand for one exercise: a swap part-way splits it.
    pub slot: i64,
    /// What was planned for each set, in order; None for one added on the way.
    pub sets: Vec<Option<PlannedSet>>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Rest {
    pub ends_at_ms: i64,
    pub full_s: i64,
    pub after_set: i64,
}

/// A time being held, or done, against the clock: a set of a warm-up, a stretch or a plank. It
/// stays with the workout, so the clock runs on while the app is away.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Hold {
    pub set_id: i64,
    pub ends_at_ms: i64,
    pub full_s: i64,
    /// Of an exercise done on one side and then the other.
    pub second_side: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Workout {
    pub id: i64,
    pub name: String,
    pub started_ms: i64,
    pub ended_ms: Option<i64>,
    pub notes: String,
    pub exercises: Vec<WorkoutExercise>,
    pub current_set: Option<i64>,
    pub rest: Option<Rest>,
    /// Never at the same time as a rest.
    pub hold: Option<Hold>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct FinishCheck {
    pub done: i64,
    pub undone: i64,
    pub routine_changed: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorkoutSummary {
    pub id: i64,
    pub name: String,
    pub started_ms: i64,
    pub ended_ms: i64,
    pub sets: i64,
    pub exercise_ids: Vec<String>,
    /// Whether it counts for weeks in a row: not where only the warm-up or a stretch of a workout
    /// that had more was done.
    pub counts: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExerciseSession {
    pub workout_id: i64,
    pub started_ms: i64,
    pub sets: Vec<Values>,
    /// The kind of each of [`sets`](Self::sets), in the same order.
    pub set_types: Vec<SetType>,
}

/// Something a set can be the best at. Which ones an exercise has depends on its kind.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum RecordKind {
    HeaviestWeight,
    /// Estimated, in grams.
    OneRepMax,
    /// Weight times reps of one set, in grams.
    SetVolume,
    MostReps,
    LeastAssistance,
    LongestDuration,
    LongestDistance,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExerciseRecord {
    pub kind: RecordKind,
    /// Grams, reps, seconds or metres, as the kind says.
    pub value: i64,
    pub workout_id: i64,
    pub started_ms: i64,
    /// The set that did it.
    pub set: Values,
}

/// The best of one workout with an exercise. Only what applies to its kind is filled.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProgressPoint {
    pub workout_id: i64,
    pub started_ms: i64,
    /// The heaviest set; with assistance, the least assisted one.
    pub weight_grams: Option<i64>,
    /// The most times `weight_grams` was lifted in one set.
    pub weight_reps: Option<i64>,
    pub one_rep_max_grams: Option<i64>,
    /// Weight times reps, all sets together, in grams.
    pub volume: Option<i64>,
    pub reps: Option<i64>,
    pub duration_s: Option<i64>,
    pub distance_m: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DoneExercise {
    pub exercise: Exercise,
    /// In how many workouts.
    pub workouts: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MuscleSets {
    pub muscle: String,
    /// The part of the body it belongs to: Chest, Back, Legs, Shoulders, Arms or Core. A muscle
    /// in none of them is its own.
    pub group: String,
    pub sets: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct BodyWeight {
    pub id: i64,
    pub grams: i64,
    pub at_ms: i64,
}

/// A part of the body the week in use trains, with less done so far than the rest.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LowGroup {
    pub group: String,
    /// The next day from today that trains it, Monday being 0, and the name of its routine.
    pub day: Option<u8>,
    pub routine: Option<String>,
}

/// What a backup file holds, to say before it replaces anything.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackupSummary {
    pub made_ms: i64,
    /// Exercises the person made and can see.
    pub exercises: i64,
    pub routines: i64,
    pub workouts: i64,
    pub body_weights: i64,
    pub weeks: i64,
    pub first_workout_ms: Option<i64>,
    pub last_workout_ms: Option<i64>,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum Theme {
    #[default]
    System,
    Dark,
    Light,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub theme: Theme,
    pub pounds: bool,
    pub miles: bool,
    pub rest_s: i64,
    pub keep_awake: bool,
    pub female_body: bool,
    /// The first time in the app is over: something was saved or a workout was started.
    pub welcomed: bool,
    /// The person said no to the alert at the end of a rest. Only Settings turns it on again.
    pub no_alerts: bool,
    /// The alert on training days. None until the person was asked or used the switch; off until then.
    pub training_alert: Option<bool>,
    /// The steps of weight someone chose for an exercise, by its id, in grams. Forgotten when the
    /// unit of weight changes.
    pub weight_steps: HashMap<String, i64>,
    /// What the empty bar weighs, in grams. None is the usual one: 20 kg, or 45 lb. Forgotten when
    /// the unit of weight changes.
    pub bar_grams: Option<i64>,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            theme: Theme::System,
            pounds: false,
            miles: false,
            rest_s: 90,
            keep_awake: true,
            female_body: false,
            welcomed: false,
            no_alerts: false,
            training_alert: None,
            weight_steps: HashMap::new(),
            bar_grams: None,
        }
    }
}

/// The person's trainer and what they share.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CoachMine {
    /// Another one means coaching started anew.
    pub relation: String,
    pub trainer_id: String,
    pub name: String,
    pub from_ms: i64,
    pub history: bool,
    pub weight: bool,
    pub notes: bool,
    /// What the service has told of the training so far.
    pub seq: i64,
    /// The trainer's plan needs a newer app to be seen.
    pub update: bool,
}

/// One day a trainer changed: what was there and what is now. None is rest.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CoachDay {
    /// 0 is Monday.
    pub day: u8,
    /// Set for a change of one date, not of the week.
    pub date: Option<String>,
    pub old: Option<String>,
    pub new: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CoachChange {
    /// `week` or `date:YYYY-MM-DD`.
    pub key: String,
    pub version: i64,
    pub at_ms: i64,
    /// The person has asked for what was before.
    pub asked: bool,
    pub seen: bool,
    pub days: Vec<CoachDay>,
}

/// One of a trainer's clients, as the list shows them.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CoachClient {
    pub relation: String,
    pub account: String,
    pub name: String,
    pub from_ms: i64,
    pub last_trained: Option<i64>,
    /// The Monday the masks are about; bit 0 is Monday.
    pub week_of: Option<String>,
    pub planned: u8,
    pub done: u8,
    /// As the service's list says it: bit 7 for an ask, the others for its days.
    pub asks: u8,
    /// Changes of the trainer's still to be sent.
    pub waiting: i64,
}

/// A client's latest body weight, and when it was weighed. A file from before the date was kept has
/// none until the client is read again.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CoachWeight {
    pub grams: i64,
    pub at_ms: Option<i64>,
}

/// What the trainer's page of a client needs besides the week.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CoachWaiting {
    /// Keys changed here and not yet sent.
    pub waiting: Vec<String>,
    /// Keys the service did not take: the date passed or is too far off.
    pub refused: Vec<String>,
    /// Keys the client asks to have back as before.
    pub asked: Vec<String>,
    /// The same asks day by day: `old` what was there, `new` what is there now.
    pub asks: Vec<CoachChange>,
}

/// A change waiting to be sent to the online service.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Outgoing {
    pub id: i64,
    /// Sent with every attempt, so that the service makes the change once.
    pub write_id: String,
    pub account: String,
    pub method: String,
    pub path: String,
    pub body: String,
    /// What the person did, to show while it waits or when it is given up.
    pub label: String,
    pub attempts: i64,
    /// Why it was given up, in words for the person. None while it waits.
    pub failed: Option<String>,
}

/// Someone a workout was trained with.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorkoutPerson {
    pub account: String,
    pub name: String,
}

/// The same routine's workout before this one, and the sets of both, warm-ups left out.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct LastSame {
    pub started_ms: i64,
    pub sets: i64,
    pub sets_now: i64,
}

/// How often the person goes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Going {
    /// All that count, ever.
    pub workouts: u32,
    /// The workouts of each of the last weeks, oldest first: twelve, or as many as there are since
    /// the week of the first workout.
    pub weeks: Vec<u32>,
    /// Weeks in a row with one, ending this week or last.
    pub in_a_row: u32,
}

/// What was done between two instants, warm-ups left out.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Totals {
    pub workouts: i64,
    pub sets: i64,
    pub minutes: i64,
}

/// Sets of one part of the body.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GroupSets {
    pub group: String,
    pub sets: i64,
}

/// Done sets of one exercise, and the main muscle they count for.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExerciseSets {
    pub exercise_id: String,
    pub name: String,
    pub muscle: String,
    pub group: String,
    pub sets: i64,
}

/// A best of one exercise on the day it was set: one for a workout and exercise, the most telling.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DayBest {
    pub exercise: Exercise,
    /// The part of the body of its main muscle, or nothing.
    pub group: String,
    pub workout_id: i64,
    pub started_ms: i64,
    pub kind: RecordKind,
    pub value: i64,
    /// The set that did it.
    pub set: Values,
}

/// An exercise that has stood still for weeks.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Stuck {
    /// When the stretch began.
    pub since_ms: i64,
    pub weeks: i64,
    /// The best set the stretch began with, which none since was better than.
    pub set: Values,
    /// A weight a smaller step up than the usual one, where the person's steps allow it.
    pub smaller_step_grams: Option<i64>,
}

/// The pause really taken between the sets of one row of a workout.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RowRest {
    pub workout_exercise_id: i64,
    pub seconds: i64,
}
