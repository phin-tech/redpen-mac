# Feature inventory

What Red Pen (the GPUI app, 0.11.7) does today, for deciding what the native app should do. Words are those of
`../redpen/CONTEXT.md`.

**Mark each row** by changing the Verdict: `Core` (useless without it), `Later`, `Change` (say how), or `Cut`.
The verdicts here are my suggestions, not decisions.

**Engine** says where the logic is now: `core`, `forges` or `mcp` means a Rust crate that can be reused as it is;
`app` means it's mixed into the GPUI front end and has to be rebuilt or moved down first.

**POC** marks what the first native slice sets out to do.

## 1. Accounts and fetching

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 1.1 | GitHub, Forgejo and Gitea accounts, several at once | forges | Built | | Settings › Accounts lists and removes them (confirmed), and a removed one's pull requests leave the lists; `ffi` tests, drive `remove-account`/`expect-accounts`/`expect-rows 0` on the copy |
| 1.2 | Sign in to GitHub through `gh`; tokens for others | forges, app | Built (display) | | Add Account sheet (Red Pen › Add Account…, shot via `adding-account`/`sheet-shot`) and `Core::add_account`/`add_gh_account` built; only the database half is tested, never run live (Forge + Keychain) |
| 1.3 | Keep an Account to some organizations | core | Later | | |
| 1.4 | Refresh every N minutes, and on demand, one or all | forges, app | Built (all) | | Timer from `refresh_minutes`, ⌘R Refresh, ⌥⌘R Read the Lists Again; spinner and error popover in the toolbar, the step in the subtitle (shot via `fetching`). Off in drives (`expect-refreshing no`); never run against a Forge here |
| 1.5 | Follow repositories | core | Later | | |
| 1.6 | Pick a pull request that asks nothing of you (⌘⇧O) | core, forges | Later | | |

## 2. Lists and triage

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 2.1 | Review Queue (Direct, Returns), Team Requests, Your Move, Waiting, Drafts, Following, Picked | core | Core | Built: drive `expect-rows`, shots | Sectioned `List` |
| 2.2 | Sidebar Places with counts | app | Core | Built: Places with badges, ⌃⌘1–6; shots | Source list with badges |
| 2.3 | "What's new since you looked" on each row | core | Core | Built: reason line on rows; shots | |
| 2.4 | Filter bar: `repo:`, `author:`, `is:`, labels, words, exclusions | core | Core | Built: `Core::load_lists(filter)` reads it with the core's `Narrow`; `.searchable` with tokens and suggestions; `ffi` tests, drive `lists-type`/`lists-expect-tokens`/`expect-rows`/`lists-expect-suggested`, shots. Typing in the field and picking a suggestion: foreground | `.searchable` with tokens |
| 2.5 | Sort and group (`sort:`, `group:`, group by repository) | core | Later | Built: `Lists::arranged`, a section per heading; View › Group by Repository; `ffi` tests, drive `lists-group`/`lists-state`/`lists-expect-sections`, shots. The menu toggle's checkmark: foreground | |
| 2.6 | Saved Searches (⌘1–9) | core, app | Later | Built: sidebar section with counts, Save Search… sheet (⌥⌘S), Delete in the row's menu, written to the settings file; `ffi` tests, drive `lists-save`/`lists-search`/`lists-expect-count`/`lists-delete`, sheet shot. ⌘1–9 and the sidebar's look: foreground (the hidden capture draws no sidebar) | Sidebar section |
| 2.7 | Snooze (presets, calendar, typed time) | core | Core | Built: Snooze › Until… (⌥⌘4), a sheet with presets, a graphical `DatePicker` and typed times (`read_when`, Typecase's date reading); `Snooze::At`, Undo/Redo; `ffi` tests, drive `lists-snooze +2d`/`undo`/`redo`, sheet shots | Sheet with date picker |
| 2.8 | Dismiss, and undo | core | Core | Built: Dismiss, Undo and Redo; drive checks | ⌘Z through `UndoManager` |
| 2.9 | Exclude a repository for a time; Only These Repositories | core | Later | Built: the lists leave out excluded and limited repositories as the GPUI app does; Pull Request › Exclude the Repository (day, week, month, good, until…), Show Only This Repository, Show Every Repository, each with Undo; `ffi` tests, drive `lists-exclude`/`lists-only` with `undo`/`redo`. Editing the limit list in Settings: not built | |
| 2.10 | Marks: your own words on a pull request | core | Later | | Finder-tag style |
| 2.11 | Stacks, including GitHub's, with `gh stack` links | core | Later | | |
| 2.12 | Single-key and leader-key control (`j`, `k`, `Space`…) | app | Change? | | Menus and standard keys first; vim keys as an option |

## 3. A pull request

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 3.1 | Description as Markdown | app | Core | Built: swift-markdown blocks; shots | A real Markdown view is needed: tables, images, code |
| 3.2 | Conversation, with bots' comments hidden | core, forges | Core | Built: kept conversation, bots folded; shots (fresh fetch not run live) | |
| 3.3 | Checks, each with its log | forges | Later | Built, never fetched live: a Checks segment (⌥⌘K), failing first with state icons, the selected one's output and its trimmed log on demand (Read Log); drive `checks-fixture`/`checks-log-fixture` feeds it, and an unfed driven run is refused; shots | `Core::fetch_checks`, `Core::check_log` (`trimmed_log`) |
| 3.4 | Open in browser, copy link or branch | app | Core | Built: menu, Share; browser not opened in drives | Share menu |
| 3.5 | Forge actions: comment, approve, request changes | forges | Core | Built, never posted live: Pull Request › On the Forge (and the row's menu), each a sheet; `Core::act` maps a flat `ForgeAction` (Rust-tested), Approve and Request Changes are reviews with no lines; drive opens, fills and sends each, refused as driven; shots | |
| 3.6 | Forge actions: merge, auto-merge, update branch, close, reopen, draft, reviewers, labels | forges | Later | Built, never run live: merges confirmed in a `confirmationDialog`, Close/Reviewers/Labels in sheets, the rest at once; then `Core::refresh_pull` fetches that one again (a merged or closed one leaves the lists, Rust-tested). Drive: each confirmed or sent, refused as driven; shots | |
| 3.7 | Tabs, kept between runs | core, app | Change? | | Native window tabs may be enough |

## 4. Changes (the diff)

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 4.1 | Unified diff with syntax colours | app (kit) | Built | Rust only | AppKit table. Rust, Swift, Go, Python, JS/JSX, TS/TSX, TOML, JSON, YAML, Markdown (its block grammar: headings, code, links; not inline emphasis), Bash by extension, files coloured on every core. Checked: a Rust test per language; bigclone's 36k rows parse in 72 ms cold, 58 ms warm (237 ms before, Rust only) |
| 4.2 | Side by side | app (kit) | Later | | |
| 4.3 | File list in folders; Viewed, folded and counted | core, app | Built | list only | Sections by folder, a Viewed checkbox (⌥⌘V), folded in the diff, "n of N viewed". Checked: `viewed`, `expect-viewed`, undo; Rust tests on fingerprints |
| 4.4 | Whole files around a change, from a local clone | core | Later | | |
| 4.5 | Hide whitespace | core | Built | | View › Hide Whitespace (⌃⌘W) parses the patch already read again through `ignore_whitespace`; notes and Viewed stay on the patch as it is. Checked: `hide-whitespace`, `expect-diff-rows`; Rust test |
| 4.6 | What's new since you last looked (⇧S) | core | Later | | |
| 4.7 | Selecting and copying text across lines | app (kit) | Built | whole lines | Custom selection over the table: drag, double and triple click, Shift to extend, within one file; ⌘C copies the text as written (tabs kept), ⌘A the file. Checked: `diff-drag`, `diff-click`, `diff-copy`, `expect-copied` on a private pasteboard |
| 4.8 | Change-to-change keys | app | Built | | View › Next/Previous Change (⌃⌘↓↑) and File (⌃⌥⌘↓↑), j/k and ⇧J/⇧K in the diff. Checked: `diff-move`, the keys, `expect-diff-at` |

## 5. Notes and reviewing

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 5.1 | Notes on lines, which follow their code | core | Built (pull requests too) | ✓ one line | Notes keyed by `PullRow.key` at `pull_head`. Checked: `pull-patch`, `show changes`, `note-in`, `expect-notes` |
| 5.2 | Inks: Wrong, Consider, Note, House; replies, resolve, edit | core | Built, less replies and editing words | shown | Each ink its colour; ink chosen in the composer (⌃⌥1–4) and the Changes menu; resolve (⌥⌘E: ⌥⌘R was Read the Lists Again’s too, and never reached it), delete (⌥⌘⌫, ⌫), undoable. Checked: `act`, `expect-note`, undo/redo; Rust tests |
| 5.3 | Promote notes and post a review (⌘Return) | core, forges | Built, never posted live | | Sheet: verdict, summary, notes in it. `Core::post_review` wraps `redpen_forges::post_review`; what goes and on which lines is Rust-tested; a driven run refuses to post. Checked: `review`, `expect-draft`, `post-review` (refused), `cancel-review` |
| 5.4 | Forge review comments on their lines; draft Answers | core, forges | Comments built; Answers Later | | Comments from the kept conversation, placed by their code: Rust-tested only, as the data copy has none |
| 5.5 | Suggested changes | core | Later | | |
| 5.6 | House note files from `docs/house-notes/` | core | Later | | |
| 5.7 | Floating cards, or blocks under lines; note fonts and styles | app | Cut? | blocks | Pick one way, no styling settings |
| 5.8 | Show or hide each kind on the diff | app | Later | | |

## 6. Local Changes

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 6.1 | Review a branch in a clone before it's a pull request (⌘O) | core | Core | Built: ⌘O, notes by keyboard; drive checks | Open Recent |
| 6.2 | Rounds: send feedback to the agent writing it (`redpen poll`) | core, mcp | Later | | |
| 6.3 | Resolve merge and rebase conflicts, with agent proposals | core, app (≈7,500 lines) | Later or Cut | | The largest single rebuild |

## 7. Agents

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 7.1 | MCP server and `redpen` commands | mcp | Core | Built: Red Pen’s binary serves the agent on the copy; one real message | Stays Rust |
| 7.2 | Agent panel: a conversation per pull request | Typecase | Core | Built: `scripts/drive` with injected events (`agent-say`…) and one real message, shots light and dark | `.inspector`, ⌥⌘A; ⌘L composer, ⌘. stops |
| 7.3 | Choice of agent, model, effort; ACP; your MCP servers | Typecase | Later | | |
| 7.4 | Built-in and own Prompts | core | Later | Built: `cargo test` (prompts.rs), the `/` menu in a drive | Ask menu, ⌃⌥⌘1–5 |
| 7.5 | Specialists, several agents at once | core, mcp | Later | | |
| 7.6 | Validate a comment | core, mcp | Later | | |
| 7.7 | Agent tours, with diagrams and threads | core, app | Later or Cut | | |
| 7.8 | `redpen review`, `redpen track` for cron | mcp | Later | keeps working | |
| 7.9 | Your other apps' tools (Corkboard, Microfiche) | Typecase | Later | | |

## 8. The app around it

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 8.1 | Menu bar extra with a count; global shortcut | app | Built | | `MenuBarExtra`: Review Queue count, first 5, Refresh, Settings. Hidden in drives; `expect-menubar` checks its count, its look is unverified. The shortcut is `hotkey` in the settings file (`ctrl+alt+super+Space`, the GPUI app's form), read into a Mac key code by `ffi/src/hotkey.rs` (tests) and registered with Carbon's `RegisterEventHotKey` (`AppAround.swift`); Settings › General shows it, records a new one, resets it, and says if another app holds it. Drive: `shell-hotkey-set`/`shell-expect-hotkey`, `shell-hotkey-register` (a stand-in ⌃⌥⇧⌘F19 for a moment), `shell-hotkey-press`. A drive never registers yours; a real press, coming forward from the background and reopening a closed window are unverified (foreground), as is what Carbon does when the GPUI app holds the same shortcut |
| 8.2 | Settings window | app, Typecase | Built | | `Settings` scene: General, Accounts, Agent, Reviewing; drive `settings`/`settings-shot`, `set-refresh`/`expect-refresh` |
| 8.3 | Themes, text size | app, Typecase | Change | | System colours and accent; no themes |
| 8.4 | Command palette (⌘K) | Typecase | Built | | View › Command Palette… (⌘K): every command that can run now, fuzzy by title, keyword or menu, with its menu and key, those run lately first; `#` lists the pull requests to go to. ↑↓ Return Escape checked in a foreground drive; `palette…` steps and shots hidden |
| 8.4a | One list of commands for menus, keys, rows' menus and the palette (`commands.rs`'s `COMMANDS`) | app | Built | | `Commands/CommandList.swift`, `AppCommands.all`: each command finds what it acts on when it runs, so a key never acts on a row it was drawn with (foreground drive: ⌥⌘1 snoozes the selected row, menu opened first or not). Drive `commands` holds the menu bar to the list (no stray item, keys match, no id or key twice); `menu-tree` |
| 8.5 | Open With: your own commands | core | Built | | `ffi/src/open_with.rs` over `redpen_core::open_with`: list, add, remove, examples, run on a pull request's folder (a clone with its head, else its Repository Copy, never fetched in a drive) or Local Changes' clone with the `REDPEN_*` variables (tests run an echo in a scratch clone). Pull Request › Open With, `open.with-1`…`9`, ⌃⇧1…9, in rows' menus and the palette, and Add a Command…; Settings › Reviewing › Open With lists them with Remove and adds an example. Drive: `shell-scratch-local`, `shell-open-with-try` (a harmless echo into the copy), `commands`, `shell-open-with 1`, `shell-expect-opened` |
| 8.6 | Hooks | core, app | Built | | `ffi/src/hooks.rs`: `hooks.toml` beside the settings, run by your login shell on a thread of their own, one at a time, as the GPUI app does: a refresh's news (`Watch`, started from the cache) and Snooze/Dismiss at once; how each went goes to the log. Off in drives unless a step turns them on. Rust tests (refresh news, hold, payload, failures); drive `shell-hooks-try`, `hold dismiss`, `hold later`, `shell-expect-hooked`, `shell-expect-log hook`. Settings › Reviewing › Hooks says where and how many. No marks in this app yet, so no `marked` events |
| 8.7 | `redpen:` links and the browser extension | core, app | Built (own scheme) | | This app's scheme is `redpen-native:` (Info's `CFBundleURLTypes`), since `redpen:` stays the GPUI app's, which the browser extension and Open in Red Pen use; `new`, `settings`, `pull/<address>` (selected if listed, else said: picking is 1.6). The agent's `redpen:note/…` and `redpen:diff/…` are followed in the Agent panel (`OpenURLAction`), opening the changes at the note or lines. `ffi/src/links.rs` tests; drive `shell-expect-scheme`, `shell-open`, `shell-link-lines`, `shell-link-note`, `expect-diff-at`. `open -g redpen-native:settings` reached a hidden drive through `application(_:open:)`; a real click in the Agent panel is unverified (the drive calls its handler); the extension still opens the GPUI app |
| 8.8 | Open at login | app | Built | | `SMAppService.mainApp` toggle in General; never registered in drives, unverified (needs a signed app) |
| 8.9 | Updates with Sparkle; release pipeline | app, scripts | Later | | |
| 8.10 | Welcome, tours, How To, made-up pull requests | app, Typecase | Cut? | | |
| 8.11 | Install the `redpen` command and agent skill | core, mcp | Built | | `ffi/src/cli.rs`: links `~/.local/bin/redpen` to `REDPEN_BINARY` (`redpen_core::cli`), installs the skill with that binary's `redpen skill install`, and says each one's state. Settings › General › Command Line and the Red Pen menu. Tests with a stand-in binary; drive `shell-cli`, `shell-install`, `shell-expect-cli` into the copy's home. A real install (moving your link to a debug build) is left to Sam |
| 8.12 | Translations | app | Cut? | | |
| 8.13 | Logs and crash reports | app | Built | | `AppLog`: `os.Logger` (subsystem `tech.phin.redpen.native`) and `~/Library/Logs/tech.phin.redpen.native/redpen.log`, with the engine's lines (hooks) through a `LogSink`; a drive logs into its copy. The engine's panics write `crash-….log` there; the next launch finds the newest report since it last looked, the engine's or macOS's `.ips` of this app, and says so with Show Report. Rust tests; drive `shell-expect-log`, `shell-crash`/`shell-expect-crash`, alert shots. A real Swift crash's `.ips` is unverified |

## Decisions to make

1. **Is leaving Rust part of the goal?** The POC reuses `core` through a small FFI crate, which is assumed here, not
   decided. Everything under `Engine: core/forges/mcp` is about 23,600 lines that would otherwise be rewritten.
2. **Who is the app for?** Several `Cut?` rows only matter if other people use Red Pen.
3. **The agent panel** (7.2) is the biggest `Core` item with nothing to reuse in Swift.
