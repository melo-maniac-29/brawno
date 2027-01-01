//! Workout tracker core. The caller passes the time in; nothing here reads the clock.
pub mod backup;
pub mod body;
pub mod catalog;
pub mod coach;
pub mod coach_book;
pub mod db;
pub mod history;
pub mod model;
mod offer;
pub mod online;
pub mod plans;
mod progress;
pub mod records;
pub mod routines;
pub mod settings;
mod state;
mod swaps;
pub mod weeks;
pub mod workout;

pub use db::Store;
pub use model::*;
pub use offer::{bar_weight, plates, stepped_weight};

pub type Result<T> = anyhow::Result<T>;
