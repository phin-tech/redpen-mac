import AppKit
import os
import SwiftUI

/// Where a move through the diff goes.
enum DiffMove {
    case nextChange, previousChange, nextFile, previousFile
}

/// How the diff is shown, and the moves asked of it from the menus. The menus act on this through the model, as the Go
/// menu does, so they work in a driven run too.
@MainActor @Observable
final class DiffState {
    /// Counts the moves asked for, so asking for the same one again moves again.
    var moves = 0
    var move = DiffMove.nextChange

    var hidesWhitespace = DiffOptions.hidesWhitespace {
        didSet { DiffOptions.hidesWhitespace = hidesWhitespace }
    }

    func ask(_ move: DiffMove) {
        self.move = move
        moves += 1
    }
}

/// What parsing a diff needs to know, read off the main thread as the engine parses.
enum DiffOptions {
    private static let key = "hidesWhitespace"
    /// A driven run starts from the default and keeps nothing, since it runs as the same app as Sam's.
    private static let driving = ProcessInfo.processInfo.environment["REDPEN_STEPS"] != nil
    private static let hides = OSAllocatedUnfairLock(
        initialState: driving ? false : UserDefaults.standard.bool(forKey: key))

    static var hidesWhitespace: Bool {
        get { hides.withLock { $0 } }
        set {
            hides.withLock { $0 = newValue }
            if !driving { UserDefaults.standard.set(newValue, forKey: key) }
        }
    }
}

/// The files of `patch` as the diff shows them: with changes only to whitespace shown as unchanged lines while Hide
/// Whitespace is on. Notes and Viewed files are still placed on the patch as it is.
func parseDiff(_ patch: String) -> [DiffFile] {
    let started = ContinuousClock.now
    let files = parsePatch(patch: DiffOptions.hidesWhitespace ? ignoreWhitespace(patch: patch) : patch)
    // Parsing and colouring, and bringing the rows across from Rust: what opening a large diff waits on.
    let rows = files.reduce(0) { $0 + $1.lines.count }
    FileHandle.standardError.write(Data("diff of \(rows) rows parsed and coloured in \(started.duration(to: .now))\n".utf8))
    return files
}

extension AppModel {
    /// Hides or shows changes only to whitespace, parsing the patch already read again: nothing is asked of git or
    /// the Forge, and the notes, kept on the patch as it is, stay where they are.
    func setHidesWhitespace(_ hides: Bool) async {
        guard diff.hidesWhitespace != hides else { return }
        diff.hidesWhitespace = hides
        guard let engine, let shown = changes else { return }
        let files = sortedByFolder(await engine.parse(shown.subject.patch))
        guard changes?.subject.key == shown.subject.key else { return }
        loads += 1
        changes?.files = files
        changes?.version = loads
    }
}

/// The View menu's part for the diff: moving from change to change and file to file, and what's shown.
struct DiffCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Divider()
            Button("Next Change") { model.diff.ask(.nextChange) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .control])
            Button("Previous Change") { model.diff.ask(.previousChange) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .control])
            Button("Next File") { model.diff.ask(.nextFile) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .control, .option])
            Button("Previous File") { model.diff.ask(.previousFile) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .control, .option])
            Toggle("Hide Whitespace", isOn: Binding(
                get: { model.diff.hidesWhitespace },
                set: { hides in Task { await model.setHidesWhitespace(hides) } }))
                .keyboardShortcut("w", modifiers: [.command, .control])
            Divider()
        }
    }
}
