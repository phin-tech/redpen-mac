//! What the SwiftUI app asks of Red Pen's core. It's the seam the app is built across, so it speaks in what a view
//! shows, flat records and a few calls, and the core's own types stay on this side of it.
//!
//! [`Core`] is the one object: it owns the database it was opened on, so a caller decides which copy is touched, and
//! each area's calls are an `impl Core` in a module of its own. Every call blocks, reading a database, running git or
//! asking a Forge; Swift makes them off the main thread.

use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};

use redpen_core::database::Database;

mod accounts;
mod actions;
mod agent;
mod cli;
mod conversation;
mod diff;
mod forge;
mod holds;
mod hooks;
mod hotkey;
mod links;
mod lists;
mod local;
mod logs;
mod notes;
mod open_with;
mod prompts;
mod queue;
mod review;
mod settings;
mod tour;

pub use accounts::{AccountRow, ForgeKind};
pub use actions::{ForgeAction, MergeWay};
pub use agent::{AgentEvent, AgentLine, AgentListener, AgentSession};
pub use cli::{CliState, Installed, cli_state, install_command, install_skill};
pub use conversation::{Said, SaidKind};
pub use diff::{DiffFile, DiffLine, LineKind, Span, SpanKind, ignore_whitespace, parse_patch};
pub use forge::{CheckRow, Progress, Refreshed};
pub use holds::Snooze;
pub use hotkey::{Hotkey, hotkey_from, read_hotkey};
pub use links::{RedPenLink, link_scheme};
pub use lists::{
    ExcludeSpan, FilterSuggestion, FilterToken, ReadFilter, SavedSearchRow, read_filter, read_when,
};
pub use local::LocalChanges;
pub use logs::{LogLevel, LogSink, install_crash_reports, set_log_sink, unseen_crash_report};
pub use notes::DiffNote;
pub use open_with::{OpenWithRow, open_with_examples};
pub use prompts::{AgentPrompt, PromptScope};
pub use queue::{CheckState, PullLabel, PullRow, QueueSection, SectionKind};
pub use review::{ForgeComment, NoteInk, RemovedNote, ReviewComment, ReviewDraft, ReviewVerdict};
pub use settings::{AgentChoice, AgentOption, ExcludedRepo, SettingsRecord};
pub use tour::{NodeChange, TourDiagram, TourEdge, TourNode, TourStop, TourView};

uniffi::setup_scaffolding!();

#[derive(Debug, thiserror::Error, uniffi::Error)]
#[uniffi(flat_error)]
pub enum FfiError {
    #[error(transparent)]
    Database(#[from] redpen_core::database::DatabaseError),
    #[error(transparent)]
    Local(#[from] redpen_core::local::LocalError),
    #[error("{0}")]
    Other(String),
}

/// Red Pen's engine, over one folder of data, laid out as `~/.config/redpen` is: `data.sqlite`, `settings.toml`
/// and `conversations/`.
#[derive(uniffi::Object)]
pub struct Core {
    // A connection can move between threads but not be shared, and Swift calls from whichever thread it's on.
    database: Mutex<Database>,
    folder: PathBuf,
    hooks: hooks::Hooks,
}

#[uniffi::export]
impl Core {
    /// Opens the data in `folder`, bringing its database up to date, which is why the app is given a copy.
    #[uniffi::constructor]
    pub fn open(folder: String) -> Result<Arc<Self>, FfiError> {
        let folder = PathBuf::from(folder);
        let database = Database::open(&folder.join("data.sqlite"))?;
        Ok(Arc::new(Self::over(database, folder)))
    }
}

impl Core {
    fn over(database: Database, folder: PathBuf) -> Self {
        Self {
            database: Mutex::new(database),
            folder,
            hooks: hooks::Hooks::default(),
        }
    }

    /// The database, for one call. A call that panicked holding it leaves it as SQLite left it, which is still whole.
    fn database(&self) -> MutexGuard<'_, Database> {
        self.database
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    #[cfg(test)]
    fn in_memory() -> Self {
        Self::over(
            Database::in_memory().expect("an empty database in memory"),
            std::env::temp_dir().join("redpen-ffi-tests"),
        )
    }
}
