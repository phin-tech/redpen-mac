//! The lists: what Red Pen last fetched, sorted into the queue's sections.

use jiff::Timestamp;
use redpen_core::pull::{Place, Waiting};
use redpen_core::{Change, Checks, Item, Lists, Section};

use crate::{Core, FfiError};

/// A list, as the queue shows it under a heading.
#[derive(uniffi::Record)]
pub struct QueueSection {
    pub kind: SectionKind,
    pub title: String,
    /// The heading its pull requests are together under, when the lists are grouped (`group:`).
    pub group: Option<String>,
    pub pulls: Vec<PullRow>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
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

#[derive(Debug, PartialEq, Eq, uniffi::Enum)]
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
    /// Picked to review, though it asks nothing of you.
    pub picked: bool,
    /// Open, or for a picked one, closed or merged (`picks.rs`).
    pub state: crate::PullState,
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

pub(crate) fn row(item: &Item, findings: u32) -> PullRow {
    let pull = &item.pull;
    PullRow {
        findings,
        key: pull.key(),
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
        picked: pull.picked,
        state: crate::PullState::Open,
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
}

#[uniffi::export]
impl Core {
    /// Every list with something in it, from what Red Pen last fetched.
    pub fn load_queue(&self) -> Result<Vec<QueueSection>, FfiError> {
        let database = self.database();
        // A removed Account's pull requests stay kept, as the GPUI app keeps them, but aren't listed.
        let accounts: Vec<i64> = database
            .accounts()?
            .iter()
            .map(|account| account.id)
            .collect();
        let mut pulls = database.cached_pulls()?;
        pulls.retain(|pull| accounts.contains(&pull.account));
        let states = self.pick_states();
        crate::picks::settle_closed(&mut pulls, &states);
        let lists = Lists::make_seen(
            pulls,
            &database.holds()?,
            &database.seen()?,
            &database.marks()?,
            Timestamp::now(),
        );
        let findings = database.open_findings()?;
        let mut sections: Vec<QueueSection> = Section::ALL
            .into_iter()
            .filter(|section| !lists.section(*section).is_empty())
            .map(|section| QueueSection {
                kind: section.into(),
                title: section.title().to_string(),
                group: None,
                pulls: lists
                    .section(section)
                    .iter()
                    .map(|item| {
                        let found = findings.get(&item.pull.key()).copied().unwrap_or(0);
                        row(item, u32::try_from(found).unwrap_or(u32::MAX))
                    })
                    .collect(),
            })
            .collect();
        crate::picks::show_states(&mut sections, &states);
        Ok(sections)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_empty_database_has_no_lists() {
        assert!(Core::in_memory().load_queue().unwrap().is_empty());
    }
}
