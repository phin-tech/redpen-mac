import AppKit
import SwiftUI

/// A capture run, for looking at the app without it coming forward: with `REDPEN_SHOT=<png>` the window is made
/// invisible, set up from the environment, saved to the file, and the app quits. `REDPEN_LOCAL=<folder>` opens that
/// clone's Local Changes, `REDPEN_APPEARANCE` forces `light` or `dark`, `REDPEN_NOTE=<words>` adds a note, `REDPEN_SELECT=<key>` selects a pull request. Vibrancy doesn't show in these.
struct Snapshot: NSViewRepresentable {
    static var path: String? { ProcessInfo.processInfo.environment["REDPEN_SHOT"] }
    let model: AppModel

    func makeNSView(context: Context) -> NSView { Probe(model: model) }
    func updateNSView(_ view: NSView, context: Context) {}

    final class Probe: NSView {
        private let model: AppModel
        private var started = false

        init(model: AppModel) {
            self.model = model
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not made from a nib") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let environment = ProcessInfo.processInfo.environment
            if let folder = environment["REDPEN_LOCAL"], !started { model.open(folder: folder) }
            guard let window, let path = Snapshot.path, !started else {
                started = true
                return
            }
            started = true
            // Off every screen rather than see-through, so lists lay out as they do in a window you can see.
            window.ignoresMouseEvents = true
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                model.selectedPull = environment["REDPEN_SELECT"] ?? model.sections.first?.pulls.first?.key
                try? await Task.sleep(for: .seconds(Double(environment["REDPEN_WAIT"] ?? "2") ?? 2))
                // A note on the first added line, to see one drawn, kept in the copy of the data.
                if let body = environment["REDPEN_NOTE"], let file = model.changes?.files.first,
                   let line = file.lines.first(where: { $0.kind == .added }) {
                    await model.addNote(path: file.path, line: line, body: body)
                    try? await Task.sleep(for: .seconds(1))
                }
                // Dismisses the first row and takes it back, saying how many rows there were at each step.
                if environment["REDPEN_DISMISS"] != nil, let pull = model.sections.first?.pulls.first {
                    let count = { [model] in model.sections.reduce(0) { $0 + $1.pulls.count } }
                    let before = count()
                    await model.hold(pull, nil)
                    let held = count()
                    model.undoManager?.undo()
                    try? await Task.sleep(for: .seconds(1))
                    FileHandle.standardError.write(Data(
                        "dismiss: \(before) rows, \(held) after, \(count()) after undo (\(model.undoManager == nil ? "no undo manager" : "undo")), selected \(model.selectedPull ?? "none")\n".utf8))
                }
                report(window.contentView)
                // A window off every screen may not have drawn yet, and a list measures its rows as it draws them.
                window.contentView?.layoutSubtreeIfNeeded()
                window.display()
                try? await Task.sleep(for: .seconds(1))
                report(window.contentView)
                save(window, to: path)
                NSApp.terminate(nil)
            }
        }

        /// Says on stderr how tall each table's rows are, to tell a capture's mistakes from the layout's own.
        private func report(_ view: NSView?) {
            guard let view else { return }
            if let table = view as? NSTableView, table.numberOfRows > 0 {
                let heights = (0..<min(table.numberOfRows, 8)).map { Int(table.rect(ofRow: $0).height) }
                let sidebar = view.enclosingScrollView?.frame.minX ?? 0 < 1
                FileHandle.standardError.write(Data(
                    "table at x \(Int(view.convert(view.bounds, to: nil).minX)): \(table.numberOfRows) rows, heights \(heights), sidebar \(sidebar)\n".utf8))
            }
            view.subviews.forEach(report)
        }

        private func save(_ window: NSWindow, to path: String) {
            guard let view = window.contentView?.superview,
                  let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { return }
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
        }
    }
}
