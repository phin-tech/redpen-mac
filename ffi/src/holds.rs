//! Snooze and Dismiss, and taking them off.

use jiff::Timestamp;
use redpen_core::{Hold, SnoozeFor};

use crate::{Core, FfiError};

/// How long a Snooze lasts, as the menus offer it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum Snooze {
    /// Three hours.
    Later,
    /// Nine tomorrow morning.
    Tomorrow,
    /// Nine next Monday morning.
    Monday,
}

#[uniffi::export]
impl Core {
    /// Snoozes the pull request `key` names, or with no `snooze` Dismisses it until something new happens on it.
    pub fn hold_pull(
        &self,
        key: String,
        place: String,
        snooze: Option<Snooze>,
    ) -> Result<(), FfiError> {
        let until = snooze.map(|snooze| {
            match snooze {
                Snooze::Later => SnoozeFor::Later,
                Snooze::Tomorrow => SnoozeFor::Tomorrow,
                Snooze::Monday => SnoozeFor::Monday,
            }
            .until(&jiff::Zoned::now())
        });
        Ok(self.database().hold(
            &key,
            &Hold {
                until,
                since: Timestamp::now(),
                place,
            },
        )?)
    }

    /// Takes a Snooze or Dismiss off, as Undo does.
    pub fn release_pull(&self, key: String) -> Result<(), FfiError> {
        Ok(self.database().release(&key)?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_hold_is_kept_until_it_is_released() {
        let core = Core::in_memory();
        core.hold_pull("1:o/r#2".into(), "review".into(), Some(Snooze::Tomorrow))
            .unwrap();
        assert!(core.database().holds().unwrap().contains_key("1:o/r#2"));
        core.release_pull("1:o/r#2".into()).unwrap();
        assert!(core.database().holds().unwrap().is_empty());
    }
}
