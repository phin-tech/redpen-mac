import SwiftUI

/// The changed files under their folders, each with whether it's been Viewed and its counts.
struct FileTree: View {
    @Bindable var model: AppModel

    var body: some View {
        let files = model.changes?.files ?? []
        let viewed = model.changes?.viewed ?? []
        let folders = Dictionary(grouping: files) { folder(of: $0.path) }
        List(selection: $model.jumpToFile) {
            ForEach(folders.keys.sorted(), id: \.self) { name in
                Section(name.isEmpty ? "Top Level" : name) {
                    ForEach(folders[name] ?? [], id: \.path) { file in
                        FileRow(file: file, viewed: viewed.contains(file.path)) {
                            Task { await model.toggleViewed(file.path) }
                        }
                        .tag(file.path)
                        .contextMenu {
                            Button(viewed.contains(file.path) ? "Mark Not Viewed" : "Mark Viewed") {
                                Task { await model.toggleViewed(file.path) }
                            }
                            Button("Copy Path") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(file.path, forType: .string)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .safeAreaInset(edge: .bottom) {
            if !files.isEmpty {
                ViewedCount(viewed: viewed.count, of: files.count)
            }
        }
    }
}

struct FileRow: View {
    let file: DiffFile
    let viewed: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Toggle("Viewed", isOn: Binding(get: { viewed }, set: { _ in toggle() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(viewed ? "Viewed: folded in the diff" : "Mark Viewed")
            Text(URL(filePath: file.path).lastPathComponent)
                .lineLimit(1)
                .foregroundStyle(viewed ? .secondary : .primary)
            Spacer()
            Text("+\(file.added)").foregroundStyle(.green).monospacedDigit()
            Text("−\(file.removed)").foregroundStyle(.red).monospacedDigit()
        }
        .font(.callout)
    }
}

struct ViewedCount: View {
    let viewed: Int
    let of: Int

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: Double(viewed), total: Double(max(of, 1)))
                .progressViewStyle(.linear)
                .frame(maxWidth: 80)
            Text("\(viewed) of \(of) viewed").font(.callout).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

/// The diff of whatever changes are shown, with notes and their actions, and the tour beside it.
struct ChangesPane: View {
    @Bindable var model: AppModel
    let changes: Changes

    var body: some View {
        DiffView(
            changes: changes, jumpToFile: $model.jumpToFile, jumpToLine: $model.jumpToLine,
            composeRequests: model.reviewing.composeRequests, moves: model.diff.moves, move: model.diff.move,
            addNote: { path, line, ink, body in
                Task { await model.addNote(path: path, line: line, ink: ink, body: body) }
            },
            selected: { note, file in
                model.reviewing.selectedNote = note
                model.reviewing.currentFile = file
            },
            act: { action, note in Task { await model.perform(action, on: note) } },
            toggleViewed: { path in Task { await model.toggleViewed(path) } })
        .inspector(isPresented: $model.showsTour) {
            TourPanel(tour: changes.tour) { model.go(to: $0) }
                .inspectorColumnWidth(min: 300, ideal: 380, max: 560)
        }
        .alert("Couldn’t Do That", isPresented: Binding(
            get: { model.reviewing.problem != nil }, set: { if !$0 { model.reviewing.problem = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(model.reviewing.problem ?? "")
        }
    }
}

extension AppModel {
    func perform(_ action: NoteAction, on note: DiffNote) async {
        switch action {
        case .resolve: await toggleResolved(note)
        case .promote: await togglePromoted(note)
        case .delete: await delete(note)
        case .ink(let ink): await setInk(note, ink)
        }
    }
}

/// A pull request: its description, or its changes, as the toolbar's switch says.
struct PullView: View {
    @Bindable var model: AppModel
    let pull: PullRow

    var body: some View {
        Group {
            switch model.reviewing.showing {
            case .description: PullDetail(model: model, pull: pull)
            case .changes: PullChanges(model: model, pull: pull)
            case .checks: ChecksView(model: model, pull: pull)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: $model.reviewing.showing) {
                    ForEach(PullShowing.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Show the description (⇧⌘1), the changes (⇧⌘2) or the checks (⌥⌘K)")
            }
        }
        .onChange(of: model.reviewing.showing, initial: true) { _, showing in
            model.reviewing.columns = showing == .changes ? .doubleColumn : .all
        }
        .task(id: PullLoad(key: pull.key, showing: model.reviewing.showing, patchFile: model.reviewing.patchFile)) {
            if model.reviewing.showing == .changes { await model.loadPullChanges(pull) }
        }
    }
}

private struct PullLoad: Hashable {
    let key: String
    let showing: PullShowing
    let patchFile: String?
}

struct PullChanges: View {
    @Bindable var model: AppModel
    let pull: PullRow

    var body: some View {
        Group {
            if let changes = model.changes, changes.subject.pull == pull.key {
                if changes.files.isEmpty {
                    ContentUnavailableView("No Changes", systemImage: "checkmark",
                                           description: Text("This pull request changes no files."))
                } else {
                    HSplitView {
                        FileTree(model: model)
                            .frame(minWidth: 180, idealWidth: 220, maxWidth: 260)
                        ChangesPane(model: model, changes: changes)
                            .frame(minWidth: 360)
                    }
                }
            } else if model.loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("Couldn’t Read the Changes", systemImage: "exclamationmark.triangle",
                                       description: Text(model.error ?? ""))
            }
        }
        .toolbar {
            ToolbarItem {
                Button("Review…", systemImage: "text.badge.checkmark") { model.openReview() }
                    .help("Post your review, with the notes added to it (⌘Return)")
                    .disabled(!model.showsPullChanges)
            }
        }
        .sheet(isPresented: $model.reviewing.composingReview) {
            ReviewSheet(model: model, pull: pull)
        }
    }
}

/// Your review: a verdict, a summary, and the notes added to it, which go on their lines.
struct ReviewSheet: View {
    @Bindable var model: AppModel
    let pull: PullRow
    @State private var summary = ""
    @State private var verdict = ReviewVerdict.comment
    @State private var draft: Result<ReviewDraft, Error>?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Review \(pull.repo) #\(pull.number)").font(.headline)
            Picker("Verdict", selection: $verdict) {
                ForEach(ReviewVerdict.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField("Summary", text: $summary, prompt: Text("What you make of it, in Markdown"), axis: .vertical)
                .lineLimit(4...8)
                .textFieldStyle(.roundedBorder)
            notes
            if let said = model.reviewing.said {
                Text(said).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Text(counted).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(model.reviewing.posting ? "Posting…" : "Post Review") {
                    Task { await model.postReview(summary: summary, verdict: verdict) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.reviewing.posting || isRefused)
            }
        }
        .padding(20)
        .frame(width: 520)
        .task(id: DraftAsk(summary: summary, verdict: verdict)) {
            draft = await model.draft(summary: summary, verdict: verdict)
        }
    }

    private var notes: some View {
        let promoted = model.promotedNotes
        return VStack(alignment: .leading, spacing: 6) {
            Text(promoted.isEmpty ? "No notes added to the review" : "Notes in the review")
                .font(.subheadline).foregroundStyle(.secondary)
            if promoted.isEmpty {
                Text("Add a note with Add to Review (⌥⌘P) in the Changes menu or the note’s menu.")
                    .font(.callout).foregroundStyle(.tertiary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(promoted, id: \.id) { note in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: note.kind.symbol).foregroundStyle(Color(nsColor: note.kind.color))
                                Text(verbatim: "\(note.path):\(note.line)").font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                Text(note.body).lineLimit(2)
                            }
                        }
                    }
                }
                .frame(maxHeight: 160)
            }
        }
    }

    private var isRefused: Bool {
        if case .failure = draft { true } else { false }
    }

    private var counted: String {
        switch draft {
        case .success(let draft):
            let folded = draft.folded > 0 ? ", \(draft.folded) in the summary as their lines have gone" : ""
            return "\(draft.comments.count) on lines\(folded)"
        case .failure(let error): return said(error)
        case nil: return ""
        }
    }
}

private struct DraftAsk: Hashable {
    let summary: String
    let verdict: ReviewVerdict
}

/// What the Changes menu acts on, published by the window, since a menu doesn't follow the model as it changes.
struct ReviewFocus {
    let model: AppModel
    let note: DiffNote?
    let file: String?
    let fileViewed: Bool
    let hasChanges: Bool
    let pullSelected: Bool
    let reviewable: Bool
}

extension FocusedValues {
    @Entry var reviewFocus: ReviewFocus?
}

extension View {
    /// Publishes what the Changes menu acts on.
    func reviewFocus(_ model: AppModel) -> some View {
        let changes = model.changes
        let file = model.reviewing.currentFile
        let shown: Bool = switch model.destination {
        case .local(let folder): changes?.folder == folder
        default: model.showsPullChanges
        }
        let inPlace: Bool = if case .place = model.destination { true } else { false }
        return focusedSceneValue(\.reviewFocus, ReviewFocus(
            model: model, note: shown ? model.selectedNote : nil, file: shown ? file : nil,
            fileViewed: file.map { changes?.viewed.contains($0) ?? false } ?? false,
            hasChanges: shown, pullSelected: inPlace && model.pull != nil,
            reviewable: model.showsPullChanges))
    }
}

/// The Changes menu: what's shown of a pull request, notes and their inks, Viewed files, and the review.
struct ReviewCommands: Commands {
    @FocusedValue(\.reviewFocus) private var focus

    var body: some Commands {
        CommandMenu("Changes") {
            Button("Show Description") { focus?.model.reviewing.showing = .description }
                .keyboardShortcut("1", modifiers: [.command, .shift])
                .disabled(focus?.pullSelected != true)
            Button("Show Changes") { focus?.model.reviewing.showing = .changes }
                .keyboardShortcut("2", modifiers: [.command, .shift])
                .disabled(focus?.pullSelected != true)
            // ⇧⌘3 would follow, but it's the Mac's screenshot.
            Button("Show Checks") { focus?.model.reviewing.showing = .checks }
                .keyboardShortcut("k", modifiers: [.command, .option])
                .disabled(focus?.pullSelected != true)
            Divider()
            Button("Add Note") { focus?.model.reviewing.composeRequests += 1 }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(focus?.hasChanges != true)
            let note = focus?.note
            Button(note?.resolved == true ? "Reopen Note" : "Resolve Note") { run(.resolve) }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(note == nil)
            Button(note?.promoted == true ? "Leave Out of Review" : "Add to Review") { run(.promote) }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(note == nil || note?.kind == .house || note?.posted == true)
            Menu("Ink") {
                ForEach(NoteInk.allCases, id: \.self) { ink in
                    Toggle(ink.title, isOn: Binding(get: { note?.kind == ink }, set: { _ in run(.ink(ink)) }))
                        .keyboardShortcut(KeyEquivalent(ink.digit), modifiers: [.control, .option])
                }
            }
            .disabled(note == nil)
            Button("Delete Note") { run(.delete) }
                .keyboardShortcut(.delete, modifiers: [.command, .option])
                .disabled(note == nil)
            Divider()
            Button(focus?.fileViewed == true ? "Mark File Not Viewed" : "Mark File Viewed") {
                guard let focus, let file = focus.file else { return }
                Task { await focus.model.toggleViewed(file) }
            }
            .keyboardShortcut("v", modifiers: [.command, .option])
            .disabled(focus?.file == nil)
            Divider()
            Button("Review…") { focus?.model.openReview() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(focus?.reviewable != true)
        }
    }

    private func run(_ action: NoteAction) {
        guard let focus, let note = focus.note else { return }
        Task { await focus.model.perform(action, on: note) }
    }
}
