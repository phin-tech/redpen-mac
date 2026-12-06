# Keys

The keyboard follows the Mac's own conventions: every command is in a menu with its key, so Help's search finds it,
and lists, sheets and text use the standard keys. `scripts/drive light shortcuts` prints every menu key and fails on
one used twice.

| Key | What | Checked hidden |
|---|---|---|
| ⌘O | Open Local Changes… | yes |
| ⌘R | Read the lists again (Refresh, once it fetches) | yes |
| ⌃⌘1 … ⌃⌘6 | Go to Everything, Review Queue, Team Requests, Your Pulls, Following, Picked | yes |
| ⌥⌘↓ / ⌥⌘↑ | Next / previous pull request, wherever the focus is | yes |
| ↓ ↑ | Move through a list (the list's own) | foreground |
| ⌘F | Find pull requests | foreground |
| ⌥⌘O | Open in browser | not run: it opens the browser |
| ⇧⌘C | Copy the branch name | foreground |
| ⌘C | Copy the selected pull request's link (in the list) | foreground |
| ⌥⌘1 / 2 / 3 | Snooze 3 hours / until tomorrow / until Monday | foreground |
| ⌥⌘4 | Snooze Until… (calendar, presets, typed time) | foreground |
| ⌘⌫, or ⌫ in the list | Dismiss until something happens | foreground |
| ⌘Z / ⇧⌘Z | Undo / Redo a Snooze or Dismiss | yes (through the undo manager) |
| ⌥⌘I | Show the inspector (the tour) | yes |
| ⌥⌘K | Show Checks (⇧⌘3 would follow ⇧⌘1/2, but it's the Mac's screenshot) | listed by `shortcuts`; acts through `@FocusedValue`, so foreground |
| ⌘1 … ⌘9 | Go to Saved Search 1 to 9 | foreground (the Go menu lists them from a focused value) |
| ⌥⌘S | Save Search… | foreground |
| Space, Return in the search field | Make a whole filter (`repo:x`) a token | foreground (drive sets the text: `lists-type`) |
| ⌃⌘S | Show or hide the sidebar | system |
| n, Return | Note on the selected line of a diff | yes |
| ⌘Return / Escape | Add the note / cancel it | yes |
| ⌃⌘↓ / ⌃⌘↑ | Next / previous change in the diff (View menu) | yes |
| ⌃⌥⌘↓ / ⌃⌥⌘↑ | Next / previous file in the diff (View menu) | yes |
| j / k, ⇧J / ⇧K | Next / previous change, next / previous file, in the diff | yes |
| ⌃⌘W | Hide Whitespace (View menu) | through the model, as the item does |
| ⌘C / ⌘A in the diff | Copy the selected text (or lines), select the file's text | sent to the diff; the menu's key needs the foreground |
| Escape in the diff | Clear the selected text | yes |
| Drag, double, triple click | Select text across lines, a word, a line | yes, as events sent to the diff's view |

"Foreground" rows are SwiftUI key handling, which needs the app active; they wait for a run Sam allows.
