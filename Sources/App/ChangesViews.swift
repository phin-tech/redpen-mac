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
                            // The Changes menu's commands, on the file clicked rather than the one selected.
                            let context = CommandContext(model: model, file: file.path)
                            ForEach(["changes.viewed", "changes.copy-path"], id: \.self) { id in
                                if let command = AppCommands.command(id) {
                                    CommandItem(command: command, context: context)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !files.isEmpty {
                // Of the files shown: only what's new may leave out some marked Viewed.
                ViewedCount(viewed: files.filter { viewed.contains($0.path) }.count, of: files.count)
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
                .truncationMode(.middle)
                .foregroundStyle(viewed ? .secondary : .primary)
            Spacer(minLength: 4)
            if file.added > 0 {
                Text("+\(file.added)").foregroundStyle(.green).monospacedDigit()
            }
            if file.removed > 0 {
                Text("−\(file.removed)").foregroundStyle(.red).monospacedDigit()
            }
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
                .frame(maxWidth: 72)
            Text("\(viewed) of \(of) viewed")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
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
            toggleViewed: { path in Task { await model.toggleViewed(path) } },
            look: model.rowsLook, toggleSince: { Task { await model.toggleSince() } }, notes: model.notesWiring)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                SinceBar(model: model)
                DiffAgentActivityBar(model: model)
            }
        }
        .task { await model.loadNoteStyle() }
        .task(id: HouseAsk(changes)) { await model.showHouseFiles() }
        .inspector(isPresented: $model.showsTour) {
            TourPanel(tour: changes.tour,
                      threads: changes.subject.pull == nil ? nil : TourThreads(model: model, changes: changes)) {
                model.go(to: $0)
            }
                .inspectorColumnWidth(min: 280, ideal: 340, max: 520)
        }
        .sheet(isPresented: Bindable(model.agent.validating).asking) {
            ValidateSheet(model: model, changes: changes, validating: model.agent.validating, setup: model.agent.setup)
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
        // An Answer isn't part of a review: it's posted to its comment's thread, now, as the GPUI app's p does.
        case .promote where note.answers != nil: await postAnswer(note)
        case .promote: await togglePromoted(note)
        case .reply: noting.open(.reply(note))
        case .edit: noting.open(.edit(note))
        case .propose: await proposeHouse(note)
        case .delete: await delete(note)
        case .ink(let ink): await setInk(note, ink)
        }
    }
}

/// The pull request's part of the window's toolbar. It's declared once, on the window, and each item watches the model
/// itself: SwiftUI builds a toolbar again, and tiles it, each time the view declaring it is drawn again, which in
/// `PullView` was at every selection and switch, and most of what they cost.
struct PullToolbar: ToolbarContent {
    let model: AppModel

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) { PullShowingPicker(model: model) }
        ToolbarItemGroup {
            PullToolbarItem(model: model) {
                // The same items whatever's shown, each dimmed by its command when it doesn't apply.
                CommandButton(id: "changes.review", model: model, symbol: "text.badge.checkmark")
                    .help("Post your review, with the notes added to it (⌘Return)")
                CommandButton(id: "checks.again", model: model, symbol: "arrow.clockwise.circle")
                    .help("Ask the Forge for the checks again")
                CommandButton(id: "pull.open-browser", model: model)
                PullShareLink(model: model)
                TourInspectorToggle(model: model)
                AgentInspectorToggle(model: model)
            }
        }
    }
}

extension Destination {
    var isLocal: Bool {
        if case .local = self { true } else { false }
    }

    var isPlan: Bool {
        if case .plan = self { true } else { false }
    }
}

/// Shows its content while a pull request is shown, and nothing in Local Changes, Plans, or with none selected.
private struct PullToolbarItem<Content: View>: View {
    let model: AppModel
    @ViewBuilder let content: Content

    var body: some View {
        if model.destination?.isLocal == true || model.destination?.isPlan == true || model.pull == nil {
            EmptyView()
        } else {
            content
        }
    }
}

/// Toggles the Tour inspector panel from the Pull Request toolbar (enabled while viewing Changes).
private struct TourInspectorToggle: View {
    let model: AppModel

    var body: some View {
        let hasTour = model.showsPullChanges && model.changes?.tour != nil
        Toggle(isOn: Binding(
            get: { model.showsTour && model.showsPullChanges },
            set: { _ in AppCommands.run("changes.tour", model) }
        )) {
            Label("Tour", systemImage: hasTour ? "map.fill" : "map")
        }
        .disabled(!model.showsPullChanges)
        .help("Show or hide the agent’s tour of these changes (⌥⌘I)")
    }
}

/// Toggles the Agent inspector panel from the toolbar, with a live working indicator when the agent is answering.
struct AgentInspectorToggle: View {
    let model: AppModel

    var body: some View {
        let busy = model.agent.isBusy(for: model.pull?.agentTopic)
            || model.agent.specialists.topic != nil
            || !model.agent.validating.running.isEmpty
        Toggle(isOn: Binding(
            get: { model.agent.shown },
            set: { _ in AppCommands.run("agent.toggle", model) }
        )) {
            HStack(spacing: 4) {
                if busy {
                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                } else {
                    Image(systemName: "sparkles")
                }
                Text("Agent")
            }
        }
        .help(busy ? "\(model.agent.agentName) is working… (⌥⌘A to view)" : "Show or hide the Agent panel (⌥⌘A)")
    }
}

/// Dottie-style live activity bar over the diff whenever the agent is answering on this pull request
/// (including after replying to an inline note) or specialists/validators are running.
struct DiffAgentActivityBar: View {
    let model: AppModel

    var body: some View {
        let topic = model.pull?.agentTopic
        let status = model.agent.liveStatus(for: topic)
        if let status {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.8)
                    Text(status)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Color.accentColor.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.24), lineWidth: 0.5))

                Spacer(minLength: 8)

                if !model.agent.shown {
                    ActionPill(title: "Show Agent", systemImage: "sparkles", tint: .accentColor) {
                        model.agent.aboutAll = false
                        model.agent.shown = true
                    }
                }
                if model.agent.isBusy(for: topic) {
                    ActionPill(title: "Stop", systemImage: "stop.fill", tint: .red) {
                        Task { await model.agent.stop(topic) }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

/// The segmented switch between the description, the changes and the checks.
private struct PullShowingPicker: View {
    @Bindable var model: AppModel

    var body: some View {
        PullToolbarItem(model: model) {
            Picker("Show", selection: $model.reviewing.showing) {
                ForEach(PullShowing.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Show the description (⇧⌘1), the changes (⇧⌘2) or the checks (⌥⌘K)")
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
        .onChange(of: model.reviewing.showing, initial: true) { _, showing in
            model.reviewing.columns = (showing == .changes || model.agent.shown) ? .doubleColumn : .all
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
                .buttonStyle(.borderedProminent)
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(maxHeight: 160)
                .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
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
