import AppKit
import Observation

/// What the sidebar can show: a Place over the lists, or a branch's Local Changes.
enum Destination: Hashable {
    case place(Place)
    case local(String)
}

enum Place: String, CaseIterable {
    case everything, review, team, yours, following, picked

    var title: String {
        switch self {
        case .everything: "Everything"
        case .review: "Review Queue"
        case .team: "Team Requests"
        case .yours: "Your Pulls"
        case .following: "Following"
        case .picked: "Picked"
        }
    }

    var symbol: String {
        switch self {
        case .everything: "tray.full"
        case .review: "eye"
        case .team: "person.2"
        case .yours: "arrow.triangle.pull"
        case .following: "star"
        case .picked: "bookmark"
        }
    }

    func holds(_ kind: SectionKind) -> Bool {
        switch self {
        case .everything: true
        case .review: kind == .review
        case .team: kind == .team
        case .yours: kind == .yourMove || kind == .waiting || kind == .drafts
        case .following: kind == .following
        case .picked: kind == .picked
        }
    }
}

/// A line of the diff to go to.
struct LinePlace: Equatable {
    var path: String
    var line: UInt32
    var oldSide: Bool
}

/// A branch's changes, read and parsed once, with its notes.
struct Changes {
    var local: LocalChanges
    var folder: String
    var files: [DiffFile]
    var notes: [DiffNote]
    var tour: TourView?
    /// Counts loads, so the diff knows when its rows are new.
    var version: Int
}

@MainActor @Observable
final class AppModel {
    var sections: [QueueSection] = []
    var destination: Destination? = .place(.everything)
    var selectedPull: String?
    var search = ""
    var folders: [String] = []
    var changes: Changes?
    var jumpToFile: String?
    var jumpToLine: LinePlace?
    var showsTour = true
    var error: String?
    var loading = false
    /// Whether the lists have been read once.
    var loaded = false
    /// The window's, for Undo Snooze and Undo Dismiss; the view hands it over.
    @ObservationIgnored var undoManager: UndoManager?

    private let database = ProcessInfo.processInfo.environment["REDPEN_DB"]
    private var loads = 0

    var place: Place {
        if case .place(let place) = destination { place } else { .everything }
    }

    var visibleSections: [QueueSection] {
        sections.filter { place.holds($0.kind) }.compactMap { section in
            guard !search.isEmpty else { return section }
            var section = section
            section.pulls = section.pulls.filter { pull in
                [pull.title, pull.repo, pull.author, pull.branch]
                    .contains { $0.localizedCaseInsensitiveContains(search) }
            }
            return section.pulls.isEmpty ? nil : section
        }
    }

    var pull: PullRow? {
        sections.lazy.flatMap(\.pulls).first { $0.key == selectedPull }
    }

    func count(_ place: Place) -> Int {
        sections.filter { place.holds($0.kind) }.reduce(0) { $0 + $1.pulls.count }
    }

    func reload() async {
        guard let database else {
            error = "No data to read. Start the app with scripts/run, which copies Red Pen’s."
            return
        }
        do {
            sections = try await Engine.queue(database)
            loaded = true
            error = nil
        } catch {
            self.error = "\(error)"
        }
    }

    /// Snoozes `pull`, or with no `snooze` Dismisses it, and moves the selection on to the row after it.
    func hold(_ pull: PullRow, _ snooze: Snooze?) async {
        guard let database else { return }
        let next = rowAfter(pull.key)
        do {
            try await Engine.hold(database, pull, snooze)
        } catch {
            self.error = "\(error)"
            return
        }
        let name = snooze == nil ? "Dismiss" : "Snooze"
        undoManager?.registerUndo(withTarget: self) { model in
            Task { @MainActor in await model.release(pull, name: name) }
        }
        undoManager?.setActionName(name)
        if selectedPull == pull.key { selectedPull = next }
        await reload()
    }

    private func release(_ pull: PullRow, name: String) async {
        guard let database else { return }
        do {
            try await Engine.release(database, pull.key)
        } catch {
            self.error = "\(error)"
            return
        }
        undoManager?.registerUndo(withTarget: self) { model in
            Task { @MainActor in await model.hold(pull, name == "Dismiss" ? nil : .later) }
        }
        undoManager?.setActionName(name)
        await reload()
        selectedPull = pull.key
    }

    /// The row shown after `key`, or before it at the end, so a hold leaves something selected.
    private func rowAfter(_ key: String) -> String? {
        let keys = visibleSections.flatMap(\.pulls).map(\.key)
        guard let at = keys.firstIndex(of: key) else { return nil }
        return keys.indices.contains(at + 1) ? keys[at + 1] : at > 0 ? keys[at - 1] : nil
    }

    func conversation(_ pull: PullRow) async -> [Said]? {
        guard let database else { return nil }
        return try? await Engine.conversation(database, pull)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Review"
        panel.message = "Choose a clone to review its branch."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(folder: url.path)
    }

    func open(folder: String) {
        if !folders.contains(folder) { folders.append(folder) }
        destination = .local(folder)
    }

    func loadChanges(_ folder: String) async {
        guard let database else { return }
        loading = true
        defer { loading = false }
        do {
            let started = ContinuousClock.now
            let (local, files) = try await Engine.changes(folder)
            let notes = try await Engine.notes(database, local)
            let tour = try await Engine.tour(database, local)
            // Another folder may have been chosen while this one was read.
            guard destination == .local(folder) else { return }
            loads += 1
            changes = Changes(local: local, folder: folder, files: files, notes: notes, tour: tour, version: loads)
            error = nil
            let lines = files.reduce(0) { $0 + $1.lines.count }
            log("read and parsed \(files.count) files, \(lines) rows in \(started.duration(to: .now))")
        } catch {
            changes = nil
            self.error = "\(error)"
        }
    }

    func addNote(path: String, line: DiffLine, body: String) async {
        guard let database, var current = changes,
              let number = line.new ?? line.old
        else { return }
        do {
            try await Engine.addNote(
                database, current.local, path: path, line: number,
                oldSide: line.new == nil, code: line.text, body: body)
            current.notes = try await Engine.notes(database, current.local)
            loads += 1
            current.version = loads
            changes = current
        } catch {
            self.error = "\(error)"
        }
    }

    /// Scrolls the diff to a tour's stop.
    func go(to stop: TourStop) {
        if let line = stop.line {
            jumpToLine = LinePlace(path: stop.path, line: line, oldSide: stop.oldSide)
        } else {
            jumpToFile = stop.path
        }
    }

    func log(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}

/// The engine's calls, each off the main thread: they read a database or run git.
enum Engine {
    @concurrent static func queue(_ database: String) async throws -> [QueueSection] {
        try loadQueue(database: database)
    }

    @concurrent static func changes(_ folder: String) async throws -> (LocalChanges, [DiffFile]) {
        let local = try localChanges(folder: folder)
        return (local, parsePatch(patch: local.patch))
    }

    @concurrent static func notes(_ database: String, _ local: LocalChanges) async throws -> [DiffNote] {
        try loadNotes(database: database, subject: local.key, repo: local.repo, patch: local.patch)
    }

    @concurrent static func hold(_ database: String, _ pull: PullRow, _ snooze: Snooze?) async throws {
        try holdPull(database: database, key: pull.key, place: pull.place, snooze: snooze)
    }

    @concurrent static func release(_ database: String, _ key: String) async throws {
        try releasePull(database: database, key: key)
    }

    @concurrent static func conversation(_ database: String, _ pull: PullRow) async throws -> [Said]? {
        try loadConversation(database: database, key: pull.key, activity: pull.activity)
    }

    @concurrent static func tour(_ database: String, _ local: LocalChanges) async throws -> TourView? {
        try loadTour(database: database, subject: local.key, head: local.head, patch: local.patch)
    }

    @concurrent static func addNote(
        _ database: String, _ local: LocalChanges, path: String, line: UInt32, oldSide: Bool,
        code: String, body: String
    ) async throws {
        _ = try RedPenAddNote(
            database, local.key, local.repo, local.head, path, line, oldSide, code, body)
    }
}

/// The generated `addNote`, under a name `Engine.addNote` doesn't hide.
private func RedPenAddNote(
    _ database: String, _ subject: String, _ repo: String, _ head: String, _ path: String,
    _ line: UInt32, _ oldSide: Bool, _ code: String, _ body: String
) throws -> Int64 {
    try addNote(
        database: database, subject: subject, repo: repo, head: head, path: path, line: line,
        oldSide: oldSide, code: code, body: body)
}
