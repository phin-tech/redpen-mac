# Red Pen, native (proof of concept)

A SwiftUI and AppKit Red Pen, written fresh beside the GPUI app in `../redpen`. What to build is in
[FEATURES.md](FEATURES.md).

```sh
scripts/run           # build everything, copy Red Pen's data, run on the copy
scripts/run --fresh   # take a new copy first
```

- `ffi/`: a small Rust crate over `../redpen/crates/core`, exported to Swift with UniFFI. It speaks in what the views
  show (flat records), so the core's types never cross. `scripts/build` regenerates `Generated/`.
- `Sources/App/`: the app. `DiffView.swift` is the diff as one `NSTableView` drawing its own lines; `TourPanel.swift`
  draws an agent tour's diagram with DottieKit, from `../dottie`.
- The app reads and writes only the database `REDPEN_DB` names; `scripts/run` makes that a copy in `.data/`.
- `REDPEN_SHOT=<png>` saves the window without showing it, then quits (`REDPEN_LOCAL=<clone>`,
  `REDPEN_APPEARANCE=light|dark`, `REDPEN_NOTE=<words>`, `REDPEN_WAIT=<seconds>`). Vibrancy and some list layout
  don't render faithfully this way.
