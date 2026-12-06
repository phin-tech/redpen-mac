# Red Pen, native

A SwiftUI and AppKit Red Pen over the Rust engine of `../redpen`. Rust keeps the logic, data, git, Forges and agents;
Swift is the shell: windows, lists, the diff, menus, keys, settings. What to build is `FEATURES.md`; words are those
of `../redpen/CONTEXT.md`, and how the GPUI app does a feature is its `AGENTS.md` and source.

## Guardrails

These protect Sam's real data and accounts; each has no exception.

- The app runs only on a copy of the data: `.data/` (made by `scripts/run --fresh`) or the throwaway copy
  `scripts/drive` makes. Open `~/.config/redpen/data.sqlite` read-only and only to copy it, with
  `sqlite3 "file:…?mode=ro" ".backup …"`: `Core.open` migrates whatever it's given.
- Forge writes (posting a review, comments, merging, any `redpen_forges::act` or `post_review`) are built and
  unit-tested with no network. Run them against a Forge only when Sam asks for that run. Forge reads (refresh, a
  pull request's diff) run only when Sam runs the app himself; drives and tests stay offline.
- Runs stay hidden: use `scripts/drive`. Ask Sam before anything that needs the foreground.
- Commit locally when a slice is done; push nothing.

## Layout

- `ffi/`: the `redpen-ffi` crate. `lib.rs` holds `Core`, one object over a data folder (`data.sqlite`,
  `settings.toml`, `conversations/`), and `FfiError`. Each area is a module with its own records and an
  `#[uniffi::export] impl Core` block: `queue`, `holds`, `notes`, `tour`, `conversation`, `local`, `diff`, `forge`,
  `agent`. Records are flat and shaped as a view shows them; the core's types stay on the Rust side.
- `Sources/App/`: the app. `AppModel.swift` (state, and `Engine`, which makes every `Core` call off the main thread
  with `@concurrent`), `Views.swift` (window, sidebar, lists, pull request), `DiffView.swift` (the diff, one
  `NSTableView` drawing its own rows), `TourPanel.swift` (DottieKit, from `../dottie`), `MarkdownView.swift`
  (swift-markdown), `Driver.swift` (scripted, hidden runs).
- `scripts/build` prints the app's binary, and only when the build worked. `scripts/run` runs it on `.data/`, with
  `REDPEN_BINARY` (Red Pen's own, built from `../redpen`) serving the agent its tools on the same copy.

## A slice

A **slice** is one group or row of `FEATURES.md`, built end to end: its Rust in a new `ffi/src/<area>.rs`, its Swift
in new files under `Sources/App/`, a `Driver` step if it needs one to be checked. A slice adds files; to an existing
file it adds only what wires it in (a `mod` line, a re-export, an `Engine` method, a menu item, a `case`). Shared
files (`lib.rs`, `AppModel.swift`, `Views.swift`, `RedPenApp.swift`, `project.yml`) change in the smallest way that
works, so slices merge cleanly.

- Driver steps go in a file of the slice's own (`Driver<Area>.swift`, as `DriverAgent.swift`), reached from
  `Driver.run` by one `case` on a prefix.
- Keys: `KEYS.md` lists every key in use. Take free ones, add yours there, and put `shortcuts` in a drive, which
  fails on a key used twice.
- Rust: `cargo fmt`, `cargo clippy --all-targets` with nothing reported, and a test for every exported call against
  `Core::in_memory()`, named as a sentence saying what it does.
- Swift 6, strict concurrency. Native parts first: `List`, `Table`, `.searchable`, `.inspector`, `Settings`,
  `CommandMenu` with keys, `UndoManager`, system colours. Everything reached by mouse is also a menu item.
- Comments say why, in plain sentences.

## Done

A slice is done when every line here holds, and its report names any that doesn't:

- `cd ffi && cargo clippy --all-targets && cargo test` pass, with no warnings.
- `scripts/build` prints a binary.
- A `scripts/drive` run exercises the slice with `expect-…` checks and passes, and shots of it in `light` and `dark`
  (`shot build/shots/<name>-light.png`) have been looked at, at the window's real size.
- `FEATURES.md`'s row says `Built`, with how it was checked.
- It's committed.

## Gotchas

- `Text` and `Image` clash with swift-markdown's types in a file that imports `Markdown`: write `SwiftUI.Text`.
- A SwiftUI `List` made before its rows arrive keeps one line's height per row; `QueueList` waits for the first load.
- A button's `keyboardShortcut` arrives through `performKeyEquivalent`; the driver's `key cmd-…` sends it that way.
- A hidden run's app is never active, so it has no key window: SwiftUI's own key handling (`onKeyPress`,
  `onDeleteCommand`, `@FocusedValue` in menus) does nothing in a drive. Menu shortcuts and AppKit views' `keyDown` do
  work. Check SwiftUI key handling in the foreground run Sam allows, listed in `KEYS.md`.
- `REDPEN_FOREGROUND=1 scripts/drive …` runs in front, with Sam's OK: the script asks LaunchServices to bring the app
  forward (an app can't activate itself), and keys go through `NSApp.sendEvent`, as a keystroke does. `app-state`
  says whether it worked.
- SwiftUI brings the menu bar's items up to date only when a menu opens, so an item's closure keeps what it was drawn
  with: a key can act on the row selected before. Commands look up their target as they run. `menu-dump` opens a
  menu's contents as clicking it would.
- `scripts/live` is the only way a run reaches a Forge: an empty data folder given bender's Account on git.phin.tech,
  and Forge calls opened by `live-check` once it has seen no other Account.
- Hidden captures show no vibrancy: the sidebar draws black. That's the capture, not the app.
- A generated Swift name can clash with one of ours: the generated `Core` methods are called through `engine.core`.
