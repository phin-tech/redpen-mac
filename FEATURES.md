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
| 1.2 | Sign in to GitHub through `gh`; tokens for others | forges, app | Built | | Add Account sheet (Red Pen › Add Account…): GitHub, Forgejo or Gitea with a host and a token, or gh’s Account (offered while there’s none); a link to the Forge’s token page and a word on read-only tokens. `Core::check_account` says what’s missing before the Forge is asked. Checked: `ffi` tests; drive `lists2-add-account` (Forgejo without a host, Gitea without a token, refused as driven), sheet shots. Never added live (Forge + Keychain) |
| 1.3 | Keep an Account to some organizations | core | Built | | Settings › Accounts: an Organizations field under each Account (`acme acme-labs`, `@acme`, `org:acme`); Return keeps them (`Core::set_account_orgs`) and refreshes. The refresh is `redpen_forges::fetch`, which honours them. Checked: `ffi` tests (kept, and a fetch kept to them keeps only theirs and what’s followed); drive `lists2-orgs`/`lists2-expect-orgs`; Settings shots. Not fetched live |
| 1.4 | Refresh every N minutes, and on demand, one or all | forges, app | Built | | Timer from `refresh_minutes`, ⌘R Refresh, ⌥⌘R Read the Lists Again; View › Refresh Account › each Account (`Core::refresh_account`); Pull Request › Refresh This Pull Request (⇧⌘R, `Core::refresh_pull`). Spinner and error popover in the toolbar, the step or the outcome in the subtitle. Checked: `ffi` tests; drives refuse the Forge and keep fixtures instead (`lists2-account-fixture`, `lists2-pull-fixture`, `ffi/fixtures/stack*.json`), through the same commands. Never run against a Forge here |
| 1.5 | Follow repositories | core | Built | | Pull Request › Follow (or Unfollow) the Repository, and Settings › Accounts › Following (owner/name or an address, through the Account on its host or the one chosen; Unfollow). Their pull requests list under Following. Checked: `ffi` tests; drive `lists2-follow…`/`lists2-expect-follows`, `place following` on a fixture; shots |
| 1.6 | Pick a pull request that asks nothing of you (⌘⇧O) | core, forges | Built | | File › Review a Pull Request… (⇧⌘O): a sheet filled from a copied address, errors in it; listed under Picked, closed or merged too with its state on the row and heading (`ffi/src/picks.rs`, states in `picked.toml`), kept through refreshes and Forge actions; Stop Reviewing un-picks; Reopen only for a closed one, Close/merges only for an open one. `ffi` tests; drive `pick-…` steps with made-up pulls; live on `sam-phinizy/redpen-sandbox`: picked #4 (closed) and #1 (merged), reopened #4 from the Forge menu. Return/Escape in the sheet need a foreground run |

## 2. Lists and triage

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 2.1 | Review Queue (Direct, Returns), Team Requests, Your Move, Waiting, Drafts, Following, Picked | core | Core | Built: drive `expect-rows`, shots | Sectioned `List` |
| 2.2 | Sidebar Places with counts | app | Core | Built: Places with badges, ⌃⌘1–6; shots | Source list with badges |
| 2.3 | "What's new since you looked" on each row | core | Core | Built: reason line on rows; shots | |
| 2.4 | Filter bar: `repo:`, `author:`, `is:`, labels, words, exclusions | core | Core | Built: `Core::load_lists(filter)` reads it with the core's `Narrow`; `.searchable` with tokens and suggestions; `ffi` tests, drive `lists-type`/`lists-expect-tokens`/`expect-rows`/`lists-expect-suggested`, shots. Typing in the field and picking a suggestion: foreground | `.searchable` with tokens |
| 2.5 | Sort and group (`sort:`, `group:`, group by repository) | core | Built | Built: `Lists::arranged`, a section per heading; View › Group by Repository; `ffi` tests, drive `lists-group`/`lists-state`/`lists-expect-sections`, shots. The menu toggle's checkmark: foreground | |
| 2.6 | Saved Searches (⌘1–9) | core, app | Built | Built: sidebar section with counts, Save Search… sheet (⌥⌘S), Delete in the row's menu, written to the settings file; `ffi` tests, drive `lists-save`/`lists-search`/`lists-expect-count`/`lists-delete`, sheet shot. ⌘1–9 and the sidebar's look: foreground (the hidden capture draws no sidebar) | Sidebar section |
| 2.7 | Snooze (presets, calendar, typed time) | core | Core | Built: Snooze › Until… (⌥⌘4), a sheet with presets, a graphical `DatePicker` and typed times (`read_when`, Typecase's date reading); `Snooze::At`, Undo/Redo; `ffi` tests, drive `lists-snooze +2d`/`undo`/`redo`, sheet shots | Sheet with date picker |
| 2.8 | Dismiss, and undo | core | Core | Built: Dismiss, Undo and Redo; drive checks | ⌘Z through `UndoManager` |
| 2.9 | Exclude a repository for a time; Only These Repositories | core | Built | Built: the lists leave out excluded and limited repositories as the GPUI app does; Pull Request › Exclude the Repository (day, week, month, good, until…), Show Only This Repository, Show Every Repository, each with Undo; `ffi` tests, drive `lists-exclude`/`lists-only` with `undo`/`redo`. Editing the limit list in Settings: not built | |
| 2.10 | Marks: your own words on a pull request | core | Built | | Finder-tag style chips on rows and under the title; Pull Request › Mark: the five usual marks as toggles, Mark… (⌃⌘M, a sheet with a word and chips) and Take the Marks Off, each undoable; `mark:` and `group:mark` filter. Checked: `ffi` tests; drive `lists2-mark`/`lists2-unmark` with undo/redo, `lists-type mark:blocked`, `group:mark`; shots |
| 2.11 | Stacks, including GitHub's, with `gh stack` links | core | Built | | Rows say `2 of 3` (the whole of “2 of 3 in stack 4, on #20” as help, or in the reason for your own); the pull request shows the stack from the bottom up, each a link to it, and GitHub’s page. Go › Up/Down the Stack (⇧⌥⌘↑↓, a native addition: the GPUI app shows a stack but has no move through it); Pull Request › Stack: Open on GitHub, Copy gh stack link, Copy gh stack merge up to Here. Checked: `ffi` tests; drive `lists2-stack`, `lists2-stack-copy`, `is:stacked` on a fixture; shots |
| 2.12 | Single-key and leader-key control (`j`, `k`, `Space`…) | app | Change? | | Menus and standard keys first; vim keys as an option |

## 3. A pull request

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 3.1 | Description as Markdown | app | Core | Built: swift-markdown blocks; shots | A real Markdown view is needed: tables, images, code |
| 3.2 | Conversation, with bots' comments hidden | core, forges | Core | Built: kept conversation, bots folded; shots (fresh fetch not run live) | |
| 3.3 | Checks, each with its log | forges | Built | Built, fetched live on the sandbox (a GitHub job’s log needs `../redpen`’s `fix-actions-log` branch): a Checks segment (⌥⌘K), failing first with state icons, the selected one's output and its trimmed log on demand (Read Log); drive `checks-fixture`/`checks-log-fixture` feeds it, and an unfed driven run is refused; shots | `Core::fetch_checks`, `Core::check_log` (`trimmed_log`) |
| 3.4 | Open in browser, copy link or branch | app | Core | Built: menu, Share; browser not opened in drives | Share menu |
| 3.5 | Forge actions: comment, approve, request changes | forges | Core | Built, never posted live: Pull Request › On the Forge (and the row's menu), each a sheet; `Core::act` maps a flat `ForgeAction` (Rust-tested), Approve and Request Changes are reviews with no lines; drive opens, fills and sends each, refused as driven; shots | |
| 3.6 | Forge actions: merge, auto-merge, update branch, close, reopen, draft, reviewers, labels | forges | Built | Built, never run live: merges confirmed in a `confirmationDialog`, Close/Reviewers/Labels in sheets, the rest at once; then `Core::refresh_pull` fetches that one again (a merged or closed one leaves the lists, Rust-tested). Drive: each confirmed or sent, refused as driven; shots | |
| 3.7 | Tabs, kept between runs | core, app | Change? | | Native window tabs may be enough |

## 4. Changes (the diff)

| # | Feature | Engine | Verdict | POC | Native Mac note |
|---|---|---|---|---|---|
| 4.1 | Unified diff with syntax colours | app (kit) | Built | Rust only | AppKit table. Rust, Swift, Go, Python, JS/JSX, TS/TSX, TOML, JSON, YAML, Markdown (its block grammar: headings, code, links; not inline emphasis), Bash by extension, files coloured on every core. Checked: a Rust test per language; bigclone's 36k rows parse in 72 ms cold, 58 ms warm (237 ms before, Rust only) |
| 4.2 | Side by side | app (kit) | Built | | View › Side by Side (⌃⌘B), kept for next time: one table of paired rows, removed beside added, a missing side shaded. A press picks the side text is selected and a note written on; notes and comments sit under their side; j/k, copy and drag work as unified. Checked: `look-split`, `expect-look-split`, `diff-click`/`diff-drag`/`diff-copy`, j and k, n opening the note box on each side (`expect-look-composer`), notes placed (`expect-look-marks`) in the `look` drive |
| 4.3 | File list in folders; Viewed, folded and counted | core, app | Built | list only | Sections by folder, a Viewed checkbox (⌥⌘V), folded in the diff, "n of N viewed". Checked: `viewed`, `expect-viewed`, undo; Rust tests on fingerprints |
| 4.4 | Whole files around a change, from a local clone | core | Built | | `diffs::widen` off the main thread once the diff shows: Local Changes from their folder on disk, a pull request from a clone of yours with its head commit (`clones::index` of Settings › Reviewing's folders, walked once a run), nothing fetched, paths kept inside the clone, files over 2 MB left. Unchanged lines more than 3 from a change, note or comment fold to a row a click, Return or the row's menu opens; View › Show Whole Files (⌃⌘A) unfolds all. The swap keeps the top line, the selected line and a note being written. Checked: Rust tests (pull from a temp clone, local from disk, `../` refused); `look-widen`, `expect-look-folds`, `look-unfold`, `look-whole`, `expect-diff-at` and `expect-look-composer` across the swap. bigclone, quiet machine, five runs: parse 128–143 ms and table shown in 82–94 ms (4 ms of it making and laying out rows), as before this slice (137–142 ms, 8–85 ms); whole files (73.7k lines into 36k rows, 503 folds) swap in 228–248 ms later; side by side or Show Whole Files makes the rows again in 18–50 ms. Return on a fold checked through the table's keys (`look-select-fold`) |
| 4.5 | Hide whitespace | core | Built | | View › Hide Whitespace (⌃⌘W) parses the patch already read again through `ignore_whitespace`; notes and Viewed stay on the patch as it is. Checked: `hide-whitespace`, `expect-diff-rows`; Rust test |
| 4.6 | What's new since you last looked (⇧S) | core | Built | | Showing a pull request's changes notes them looked at (`see_changes`) with the head shown; a bar over the diff says when there are new commits since, and View › Show Only What's New (⌃⌘N, ⇧S in the diff) shows only those, compared in a clone with both commits, else asked of the Forge (`redpen_forges::compare`, refused in drives). Notes, Viewed and the review stay on the whole patch; notes on removed lines aren't placed, nor written, while only what's new shows, since its old side is the commit last looked at. Checked: Rust tests on seeing and on comparing in a temp clone; `look-seen`, `look-since`, `key S`, `expect-look-since`, `expect-files` in the `look` drive. The Forge's compare is unverified: no live run |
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
| 5.8 | Show or hide each kind on the diff | app | Built | | View › On the Diff: Notes, the Forge's Comments, House Notes, the Tour (the stop last gone to from the tour, pinned under its lines), Show All; for the open changes only. Hidden kinds are left out of the rows, not the data, so the review and counts are unchanged; a hidden selected note is let go. Checked: `look-layer`, `look-pin`, `look-show-all`, `expect-look-marks` in the `look` drive |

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
| 7.3 | Choice of agent, model, effort; ACP; your MCP servers | Typecase | Built | | Settings › Agent: agent, model and effort from `typecase_agent::offered` (kept per agent in `chosen`, cleared from the file when set back), an ACP command line of your own (the ACP registry isn't ported), MCP servers pasted as JSON (merged by name) with Remove, all given to the panel's agent. One real run (`REDPEN_TRY_AGENT`, Claude with haiku and low chosen) answered; that the model reached it isn't recorded, and pasted servers and allowed apps were never seen by a real agent. `ffi` tests; drive `agent2-steps.sh` (`ai-paste`, `ai-choose`, `ai-acp`, `expect-ai-…`), shots `a2-settings-agent-light/dark` |
| 7.4 | Built-in and own Prompts | core | Built | Built: `cargo test` (prompts.rs), the `/` menu in a drive | Ask menu, ⌃⌥⌘1–5 |
| 7.5 | Specialists, several agents at once | core, mcp | Built (stand-in) | | Review It with Specialists and Stop the Specialists (Ask menu, `/specialists`, `/stop-specialists`), one at a time on a thread of their own through `redpen_mcp::review_command`, a banner in the Agent panel with Stop, what they came to kept in the conversation; listed, or what's wrong with them, in Settings › Agent. Driven with a stand-in only, since a real run fetches a Repository Copy (a Forge read); `ffi` tests of the plan and the summary |
| 7.6 | Validate a comment | core, mcp | Built (stand-in) | | Changes › Validate the Comment… (⌃⌥⌘V): a sheet choosing the comment (notes and review comments), agent, model and effort; `redpen_mcp::validate` in a copy of the data, its verdict a note under the comment and a line in the conversation. `ffi` tests keep a verdict as a reply; drive `ai-validate-…` with a stand-in answer, shot `a2-validate-light/dark`. Never run for real (a Forge read) |
| 7.7 | Agent tours, with diagrams and threads | core, app | Built | | The tour panel's diagram (DottieKit) and a thread under each stop of a pull request's tour: Ask about this stop sends the GPUI app's question to the agent, which answers with `tour_reply`; the thread is read again while an answer's awaited. The question names the lines where the stop's code is now, as the panel shows them. `ffi` tests; drive `ai-tour ffi/fixtures/tour.json`, `ai-tour-ask`, `ai-tour-reply`, `expect-ai-thread 2`, shots `a2-tour-light/dark` |
| 7.8 | `redpen review`, `redpen track` for cron | mcp | Built | keeps working | The binary is `../redpen`'s, reading the data beside `REDPEN_SETTINGS`; the app sets that to its own folder, so its agents and the specialists' collector use it too. The Agent panel reads a conversation's file again when it changes (`agent_transcript_stamp`, every 3 s while open). Checked: `redpen review nobody/nothing#1` on a copy says it isn't tracked there; `track` under `REDPEN_AGENT` refuses; drive `ai-record` then `expect-agent-said`; `ffi` test |
| 7.9 | Your other apps' tools (Corkboard, Microfiche) | Typecase | Built | | Found with `typecase_agent::discovery` (read only: the native app doesn't announce itself, so the real apps aren't pointed at it); Settings › Apps switches each, and the Agent panel asks about new ones (Allow, Not Now, Never); allowed ones' tools go to the agent. Drive `ai-apps` with made-up apps (`REDPEN_APPS`), shots `a2-settings-apps-light/dark`, `a2-apps-banner-light` |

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
