//! What the SwiftUI app asks of Red Pen's core. It's the seam the app is ported across, so it speaks in what a view
//! shows, flat records and a few calls, and the core's own types stay on this side of it.
//!
//! Every call opens the database it's given and nothing else, so a caller decides which copy is touched.

use std::path::Path;

use jiff::Timestamp;
use redpen_core::database::Database;
use redpen_core::local::Checkout;
use redpen_core::notes::{self, Ink, Lines, NewNote, Side};
use redpen_core::pull::{Place, Waiting};
use redpen_core::{Change, Checks, Item, Lists, Section};

mod diff;
pub use diff::{DiffFile, DiffLine, LineKind, Span, SpanKind, parse_patch};

uniffi::setup_scaffolding!();

#[derive(Debug, thiserror::Error, uniffi::Error)]
#[uniffi(flat_error)]
pub enum FfiError {
    #[error(transparent)]
    Database(#[from] redpen_core::database::DatabaseError),
    #[error(transparent)]
    Local(#[from] redpen_core::local::LocalError),
}

/// A list, as the queue shows it under a heading.
#[derive(uniffi::Record)]
pub struct QueueSection {
    pub kind: SectionKind,
    pub title: String,
    pub pulls: Vec<PullRow>,
}

#[derive(Clone, Copy, uniffi::Enum)]
pub enum SectionKind {
    Picked,
    Review,
    Team,
    YourMove,
    Waiting,
    Drafts,
    Following,
}

impl From<Section> for SectionKind {
    fn from(section: Section) -> Self {
        match section {
            Section::Picked => Self::Picked,
            Section::Review => Self::Review,
            Section::Team => Self::Team,
            Section::YourMove => Self::YourMove,
            Section::Waiting => Self::Waiting,
            Section::Drafts => Self::Drafts,
            Section::Following => Self::Following,
        }
    }
}

#[derive(uniffi::Enum)]
pub enum CheckState {
    Failing,
    Pending,
    Passing,
    None,
}

#[derive(uniffi::Record)]
pub struct PullLabel {
    pub name: String,
    pub rgb: u32,
}

#[derive(uniffi::Record)]
pub struct PullRow {
    pub key: String,
    pub repo: String,
    pub number: u64,
    pub title: String,
    pub author: String,
    pub body: String,
    pub branch: String,
    pub base: String,
    pub url: String,
    /// Seconds since 1970.
    pub activity: i64,
    pub checks: CheckState,
    pub conflicts: bool,
    /// Why it's listed, or what's new on it.
    pub reason: String,
    pub changed: bool,
    pub findings: u32,
    pub labels: Vec<PullLabel>,
    /// The list it's in, as a hold keeps it, so a hold ends when it moves to another.
    pub place: String,
    pub draft: bool,
}

/// Why a row is listed. The GPUI app says this in `view.rs`; porting it for good means moving it to the core.
fn reason(item: &Item) -> String {
    if !item.changes.is_empty() {
        return item
            .changes
            .iter()
            .take(2)
            .map(Change::describe)
            .collect::<Vec<_>>()
            .join(" · ");
    }
    match &item.place {
        Place::Review(Waiting::Direct) => "Asked for your review".into(),
        Place::Review(Waiting::Return) => "New activity since your review".into(),
        Place::Review(Waiting::Team(teams)) => format!("For {}", teams.join(", ")),
        Place::Following => "Following".into(),
        Place::Picked => "Picked for review".into(),
        Place::Yours(_) => item.status(),
    }
}

/// Every list with something in it, from what Red Pen last fetched into the database at `database`.
#[uniffi::export]
pub fn load_queue(database: String) -> Result<Vec<QueueSection>, FfiError> {
    let database = Database::open(Path::new(&database))?;
    let lists = Lists::make_seen(
        database.cached_pulls()?,
        &database.holds()?,
        &database.seen()?,
        &database.marks()?,
        Timestamp::now(),
    );
    let findings = database.open_findings()?;
    Ok(Section::ALL
        .into_iter()
        .filter(|section| !lists.section(*section).is_empty())
        .map(|section| QueueSection {
            kind: section.into(),
            title: section.title().to_string(),
            pulls: lists
                .section(section)
                .iter()
                .map(|item| {
                    let pull = &item.pull;
                    let key = pull.key();
                    PullRow {
                        findings: findings.get(&key).map_or(0, |&n| n as u32),
                        key,
                        repo: pull.repo.clone(),
                        number: pull.number,
                        title: pull.title.clone(),
                        author: pull.author.clone(),
                        body: pull.body.clone(),
                        branch: pull.branch.clone(),
                        base: pull.base.clone(),
                        url: pull.url.clone(),
                        activity: pull.activity.as_second(),
                        checks: match pull.checks {
                            Checks::Failing => CheckState::Failing,
                            Checks::Pending => CheckState::Pending,
                            Checks::Passing => CheckState::Passing,
                            Checks::None => CheckState::None,
                        },
                        conflicts: pull.conflicts,
                        reason: reason(item),
                        place: item.place.key().to_string(),
                        draft: pull.draft,
                        changed: !item.changes.is_empty(),
                        labels: pull
                            .labels
                            .iter()
                            .map(|label| PullLabel {
                                name: label.name.clone(),
                                rgb: label.rgb(),
                            })
                            .collect(),
                    }
                })
                .collect(),
        })
        .collect())
}

/// A branch in a clone, read as Local Changes.
#[derive(uniffi::Record)]
pub struct LocalChanges {
    pub key: String,
    pub repo: String,
    pub name: String,
    pub base: String,
    pub head: String,
    pub patch: String,
}

#[uniffi::export]
pub fn local_changes(folder: String) -> Result<LocalChanges, FfiError> {
    let checkout = Checkout::open(Path::new(&folder))?;
    Ok(LocalChanges {
        key: checkout.key(),
        name: checkout.name(),
        patch: checkout.diff()?,
        repo: checkout.repo,
        base: checkout.base,
        head: checkout.head,
    })
}

#[derive(uniffi::Record)]
pub struct DiffNote {
    pub id: i64,
    pub path: String,
    /// The line it's shown under, on the old side or the new.
    pub line: u32,
    pub old_side: bool,
    pub ink: String,
    pub body: String,
    pub by: String,
}

/// The notes on `subject` that still have their code in `patch`, each where that code is now.
#[uniffi::export]
pub fn load_notes(
    database: String,
    subject: String,
    repo: String,
    patch: String,
) -> Result<Vec<DiffNote>, FfiError> {
    let database = Database::open(Path::new(&database))?;
    Ok(database
        .notes(&subject, &repo)?
        .into_iter()
        .filter_map(|note| {
            let side = note.lines.map_or(Side::New, |lines| lines.side);
            let lines = notes::place(&note, &notes::lines_of(&patch, &note.path, side))?;
            Some(DiffNote {
                id: note.id,
                path: note.path,
                line: lines.end,
                old_side: lines.side == Side::Old,
                ink: note.ink.label().to_string(),
                body: note.body,
                by: note.by,
            })
        })
        .collect())
}

/// Keeps a note of yours on one line.
#[expect(
    clippy::too_many_arguments,
    reason = "UniFFI hands Swift these as named arguments"
)]
#[uniffi::export]
pub fn add_note(
    database: String,
    subject: String,
    repo: String,
    head: String,
    path: String,
    line: u32,
    old_side: bool,
    code: String,
    body: String,
) -> Result<i64, FfiError> {
    let database = Database::open(Path::new(&database))?;
    let side = if old_side { Side::Old } else { Side::New };
    Ok(database.add_note(&NewNote {
        repo,
        pull: Some(subject),
        head,
        path,
        lines: Some(Lines {
            side,
            start: line,
            end: line,
        }),
        code,
        ink: Ink::Note,
        body,
        by: "you".to_string(),
        reply_to: None,
        suggestion: None,
        answers: None,
    })?)
}

/// A tour an agent made of the changes, as the native app shows it.
#[derive(uniffi::Record)]
pub struct TourView {
    pub title: String,
    pub summary: String,
    pub watch_out: Vec<String>,
    pub by: String,
    pub stops: Vec<TourStop>,
    pub diagram: Option<TourDiagram>,
}

#[derive(uniffi::Record)]
pub struct TourStop {
    pub chapter: Option<String>,
    pub path: String,
    /// The last line it's on, where it's found now; none for a whole file, or code that's gone.
    pub line: Option<u32>,
    pub old_side: bool,
    pub title: String,
    pub body: String,
    pub watch_out: Option<String>,
}

#[derive(uniffi::Record)]
pub struct TourDiagram {
    pub caption: Option<String>,
    pub nodes: Vec<TourNode>,
    pub edges: Vec<TourEdge>,
}

#[derive(uniffi::Enum)]
pub enum NodeChange {
    Context,
    Added,
    Changed,
    Removed,
}

#[derive(uniffi::Record)]
pub struct TourNode {
    pub id: String,
    pub label: String,
    pub detail: Option<String>,
    pub change: NodeChange,
    /// The stop it goes to, counted from 1.
    pub stop: Option<u32>,
}

#[derive(uniffi::Record)]
pub struct TourEdge {
    pub from: String,
    pub to: String,
    pub label: Option<String>,
    pub dashed: bool,
}

/// The tour of `subject` made at `head`, with each stop found where its code is now in `patch`.
#[uniffi::export]
pub fn load_tour(
    database: String,
    subject: String,
    head: String,
    patch: String,
) -> Result<Option<TourView>, FfiError> {
    use redpen_core::tours::NodeKind;
    let database = Database::open(Path::new(&database))?;
    let Some(tour) = database.tour(&subject, &head)? else {
        return Ok(None);
    };
    let stops = tour
        .stops
        .into_iter()
        .map(|stop| {
            let side = stop.lines.map_or(Side::New, |lines| lines.side);
            let found = notes::find(
                &stop.code,
                stop.lines,
                side,
                &notes::lines_of(&patch, &stop.path, side),
            );
            TourStop {
                chapter: stop.chapter,
                line: found.map(|lines| lines.end),
                old_side: side == Side::Old,
                path: stop.path,
                title: stop.title,
                body: stop.body,
                watch_out: stop.watch_out,
            }
        })
        .collect();
    Ok(Some(TourView {
        title: tour.title,
        summary: tour.summary,
        watch_out: tour.watch_out,
        by: tour.by,
        stops,
        diagram: tour.diagram.map(|diagram| TourDiagram {
            caption: diagram.caption,
            nodes: diagram
                .nodes
                .into_iter()
                .map(|node| TourNode {
                    id: node.id,
                    label: node.label,
                    detail: node.detail,
                    change: match node.kind {
                        NodeKind::Context => NodeChange::Context,
                        NodeKind::Added => NodeChange::Added,
                        NodeKind::Changed => NodeChange::Changed,
                        NodeKind::Removed => NodeChange::Removed,
                    },
                    stop: node.stop.map(|stop| stop as u32),
                })
                .collect(),
            edges: diagram
                .edges
                .into_iter()
                .map(|edge| TourEdge {
                    from: edge.from,
                    to: edge.to,
                    label: edge.label,
                    dashed: edge.dashed,
                })
                .collect(),
        }),
    }))
}

/// How long a Snooze lasts, as the menus offer it.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum Snooze {
    /// Three hours.
    Later,
    /// Nine tomorrow morning.
    Tomorrow,
    /// Nine next Monday morning.
    Monday,
}

/// Snoozes the pull request `key` names, or with no `snooze` Dismisses it until something new happens on it.
#[uniffi::export]
pub fn hold_pull(
    database: String,
    key: String,
    place: String,
    snooze: Option<Snooze>,
) -> Result<(), FfiError> {
    use redpen_core::{Hold, SnoozeFor};
    let database = Database::open(Path::new(&database))?;
    let until = snooze.map(|snooze| {
        let now = jiff::Zoned::now();
        match snooze {
            Snooze::Later => SnoozeFor::Later,
            Snooze::Tomorrow => SnoozeFor::Tomorrow,
            Snooze::Monday => SnoozeFor::Monday,
        }
        .until(&now)
    });
    Ok(database.hold(
        &key,
        &Hold {
            until,
            since: Timestamp::now(),
            place,
        },
    )?)
}

/// Takes a Snooze or Dismiss off, as Undo does.
#[uniffi::export]
pub fn release_pull(database: String, key: String) -> Result<(), FfiError> {
    Ok(Database::open(Path::new(&database))?.release(&key)?)
}

#[derive(uniffi::Enum)]
pub enum SaidKind {
    Reply,
    /// A review, with its verdict in words: Approved, Changes requested, Commented.
    Review { verdict: String },
    /// A comment on a line of a file.
    Inline { path: String, line: Option<u32> },
}

#[derive(uniffi::Record)]
pub struct Said {
    pub author: String,
    /// Seconds since 1970.
    pub at: i64,
    pub body: String,
    pub kind: SaidKind,
    pub bot: bool,
}

/// What was said on the pull request `key` names, as Red Pen last kept it at `activity`; none if it wasn't kept then.
#[uniffi::export]
pub fn load_conversation(
    database: String,
    key: String,
    activity: i64,
) -> Result<Option<Vec<Said>>, FfiError> {
    use redpen_core::{CommentKind, Verdict};
    let database = Database::open(Path::new(&database))?;
    let Ok(activity) = Timestamp::from_second(activity) else {
        return Ok(None);
    };
    Ok(database.conversation(&key, activity)?.map(|comments| {
        redpen_core::conversation(comments)
            .into_iter()
            .map(|comment| Said {
                author: comment.author,
                at: comment.at.as_second(),
                body: comment.body,
                bot: comment.bot,
                kind: match comment.kind {
                    CommentKind::Reply => SaidKind::Reply,
                    CommentKind::Review(verdict) => SaidKind::Review {
                        verdict: match verdict {
                            Verdict::Approved => "Approved",
                            Verdict::ChangesRequested => "Changes requested",
                            Verdict::Commented => "Commented",
                        }
                        .to_string(),
                    },
                    CommentKind::Inline { path, line, .. } => SaidKind::Inline { path, line },
                },
            })
            .collect()
    }))
}
