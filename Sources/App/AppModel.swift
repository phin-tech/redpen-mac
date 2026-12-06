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
    /// Set by Find (⌘F) to put the focus in the search field.
    var searchFocused = false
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

    let engine: Engine?
    /// Fetching from the Forges, and the timer that does it (`Refresh.swift`).
    let fetch = FetchState()
    /// The Settings window's (`SettingsWindow.swift`).
    let preferences: Preferences
    private var loads = 0
    let agent: AgentModel

    init() {
        var failure: String?
        do {
            engine = try Engine.open()
        } catch {
            engine = nil
            failure = "\(error)"
        }
        preferences = Preferences(engine: engine)
        agent = AgentModel(engine: engine)
        error = failure
    }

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
        guard let engine else {
            if error == nil { error = "No data to read. Start the app with scripts/run, which copies Red Pen’s." }
            return
        }
        do {
            sections = try await engine.queue()
            loaded = true
            error = nil
        } catch {
            self.error = "\(error)"
        }
    }

    /// Snoozes `pull`, or with no `snooze` Dismisses it, and moves the selection on to the row after it. Undo takes
    /// it off, and Redo puts the same hold back.
    func hold(_ pull: PullRow, _ snooze: Snooze?) async {
        let next = rowAfter(pull.key)
        guard await apply(hold: true, pull, snooze) else { return }
        registerInverse(of: true, pull, snooze)
        if selectedPull == pull.key { selectedPull = next }
    }

    /// Registers what undoes the hold (`held`) or the release just made. The inverse is registered before its own work
    /// starts, while the undo manager is still undoing or redoing, so it's filed as the redo or the undo it is.
    private func registerInverse(of held: Bool, _ pull: PullRow, _ snooze: Snooze?) {
        undoManager?.registerUndo(withTarget: self) { model in
            model.registerInverse(of: !held, pull, snooze)
            Task { @MainActor in
                await model.apply(hold: !held, pull, snooze)
                if held { model.selectedPull = pull.key }
            }
        }
        undoManager?.setActionName(snooze == nil ? "Dismiss" : "Snooze")
    }

    /// Holds or releases `pull` in the engine, then reads the lists again.
    @discardableResult
    private func apply(hold: Bool, _ pull: PullRow, _ snooze: Snooze?) async -> Bool {
        guard let engine else { return false }
        do {
            if hold { try await engine.hold(pull, snooze) } else { try await engine.release(pull.key) }
        } catch {
            self.error = "\(error)"
            return false
        }
        await reload()
        return true
    }

    /// The row shown after `key`, or before it at the end, so a hold leaves something selected.
    private func rowAfter(_ key: String) -> String? {
        let keys = visibleSections.flatMap(\.pulls).map(\.key)
        guard let at = keys.firstIndex(of: key) else { return nil }
        return keys.indices.contains(at + 1) ? keys[at + 1] : at > 0 ? keys[at - 1] : nil
    }

    func conversation(_ pull: PullRow) async -> [Said]? {
        guard let engine else { return nil }
        return try? await engine.conversation(pull)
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
        guard let engine else { return }
        loading = true
        defer { loading = false }
        do {
            let started = ContinuousClock.now
            let (local, files) = try await engine.changes(folder)
            let notes = try await engine.notes(local)
            let tour = try await engine.tour(local)
            let previousFolder = changes?.folder
            // Another folder may have been chosen while this one was read.
            guard destination == .local(folder) else { return }
            loads += 1
            changes = Changes(local: local, folder: folder, files: files, notes: notes, tour: tour, version: loads)
            // The inspector is the tour's; with none it would only say so, taking the diff's room.
            if changes?.folder != previousFolder { showsTour = tour != nil }
            error = nil
            let lines = files.reduce(0) { $0 + $1.lines.count }
            log("read and parsed \(files.count) files, \(lines) rows in \(started.duration(to: .now))")
        } catch {
            changes = nil
            self.error = "\(error)"
        }
    }

    func addNote(path: String, line: DiffLine, body: String) async {
        guard let engine, var current = changes,
              let number = line.new ?? line.old
        else { return }
        do {
            try await engine.addNote(
                current.local, path: path, line: number,
                oldSide: line.new == nil, code: line.text, body: body)
            current.notes = try await engine.notes(current.local)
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

/// The engine's calls, each off the main thread: they read a database, run git or ask a Forge.
struct Engine: Sendable {
    let core: Core

    /// The engine over the folder of data `REDPEN_DATA` names, which `scripts/run` makes a copy of Red Pen's.
    static func open() throws -> Engine? {
        guard let folder = ProcessInfo.processInfo.environment["REDPEN_DATA"] else { return nil }
        return Engine(core: try Core.open(folder: folder))
    }

    @concurrent func queue() async throws -> [QueueSection] {
        try core.loadQueue()
    }

    @concurrent func changes(_ folder: String) async throws -> (LocalChanges, [DiffFile]) {
        let local = try core.localChanges(folder: folder)
        return (local, parsePatch(patch: local.patch))
    }

    @concurrent func notes(_ local: LocalChanges) async throws -> [DiffNote] {
        try core.loadNotes(subject: local.key, repo: local.repo, patch: local.patch)
    }

    @concurrent func hold(_ pull: PullRow, _ snooze: Snooze?) async throws {
        try core.holdPull(key: pull.key, place: pull.place, snooze: snooze)
    }

    @concurrent func release(_ key: String) async throws {
        try core.releasePull(key: key)
    }

    @concurrent func conversation(_ pull: PullRow) async throws -> [Said]? {
        try core.loadConversation(key: pull.key, activity: pull.activity)
    }

    @concurrent func tour(_ local: LocalChanges) async throws -> TourView? {
        try core.loadTour(subject: local.key, head: local.head, patch: local.patch)
    }

    @concurrent func addNote(
        _ local: LocalChanges, path: String, line: UInt32, oldSide: Bool, code: String, body: String
    ) async throws {
        _ = try core.addNote(
            subject: local.key, repo: local.repo, head: local.head, path: path, line: line,
            oldSide: oldSide, code: code, body: body)
    }
}
