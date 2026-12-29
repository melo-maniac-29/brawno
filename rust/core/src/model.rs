//! Plain data. Weight is in grams, distance in metres, time in seconds, instants in epoch milliseconds.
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

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RoutineExercise {
    pub exercise_id: String,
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
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WorkoutExercise {
    pub id: i64,
    pub exercise: Exercise,
    pub notes: String,
    pub sets: Vec<WorkoutSet>,
    pub alternatives: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Rest {
    pub ends_at_ms: i64,
    pub full_s: i64,
    pub after_set: i64,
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
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExerciseSession {
    pub workout_id: i64,
    pub started_ms: i64,
    pub sets: Vec<Values>,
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
    /// Swap and Form have been pointed out in a workout.
    pub pointed_out: bool,
    /// The person said no to the alert at the end of a rest. Only Settings turns it on again.
    pub no_alerts: bool,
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
            pointed_out: false,
            no_alerts: false,
        }
    }
}
