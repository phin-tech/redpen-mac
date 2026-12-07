import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        NavigationSplitView(columnVisibility: $model.reviewing.columns) {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 300)
                .guideTarget("sidebar")
        } content: {
            QueueColumn(model: model).guideTarget("lists")
        } detail: {
            DetailColumn(model: model).guideTarget("pull")
        }
        .toolbar {
            FetchStatus(model: model)
            PullToolbar(model: model)
        }
        .listsSheets(model)
        .triageSheets(model)
        .task { await model.reload() }
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in model.undoManager = manager }
        .task(id: model.destination) {
            if case .local(let folder) = model.destination { await model.loadChanges(folder) }
        }
    }
}

// The columns are views of their own, so what they read (the selection, the lists) draws them again and not the
// window's root, whose toolbar SwiftUI would build again with it.

/// The middle column: the queue's lists, or Local Changes' files.
struct QueueColumn: View {
    let model: AppModel

    var body: some View {
        Group {
            if case .local = model.destination {
                FileList(model: model)
            } else if model.loaded || model.error != nil {
                QueueList(model: model)
            } else {
                // The list is made once there are rows, so it measures them at its real width; rows that arrive
                // in a list made empty keep one line's height.
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationSplitViewColumnWidth(min: 280, ideal: 360, max: 520)
    }
}

/// The pull request, or Local Changes, with the Agent panel beside it.
struct DetailColumn: View {
    let model: AppModel

    var body: some View {
        if case .local = model.destination {
            ChangesDetail(model: model)
        } else {
            Group {
                if let pull = model.pull {
                    PullView(model: model, pull: pull)
                } else {
                    ContentUnavailableView(
                        "No Pull Request Selected", systemImage: "arrow.triangle.pull",
                        description: Text("Choose one from the list."))
                }
            }
            // Pull requests kept in tabs (`Tabs.swift`).
            .safeAreaInset(edge: .top, spacing: 0) { TabStrip(model: model) }
            .inspector(isPresented: Bindable(model.agent).shown) {
                AgentPanel(model: model).inspectorColumnWidth(min: 300, ideal: 380, max: 600)
                    .environment(\.openURL, OpenURLAction { model.around.handle($0, in: model) })
            }
        }
    }
}

struct Sidebar: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.destination) {
            Section("Places") {
                ForEach(Place.allCases, id: \.self) { place in
                    if [.everything, .review, .yours].contains(place) || model.count(place) > 0 {
                        Label(place.title, systemImage: place.symbol)
                            .badge(model.count(place))
                            .tag(Destination.place(place))
                    }
                }
            }
            SavedSearchesSection(model: model)
            Section("Local Changes") {
                ForEach(model.folders, id: \.self) { folder in
                    Label(URL(filePath: folder).lastPathComponent, systemImage: "folder")
                        .help(folder)
                        .tag(Destination.local(folder))
                }
                CommandButton(id: "local.open", model: model, title: "Open Folder…", symbol: "plus")
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct QueueList: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.selectedPull) {
            ForEach(model.visibleSections, id: \.sectionID) { section in
                Section {
                    ForEach(section.pulls, id: \.key) { pull in
                        PullRowView(pull: pull)
                            .tag(pull.key)
                            .swipeActions(edge: .trailing) {
                                Button("Dismiss", systemImage: "checkmark") { run("pull.dismiss", on: pull) }
                                    .tint(.green)
                                Button("Snooze", systemImage: "moon.zzz") { run("pull.snooze-tomorrow", on: pull) }
                                    .tint(.indigo)
                            }
                    }
                } header: {
                    SectionHeading(section: section)
                }
            }
        }
        .listStyle(.inset)
        // A List made with no rows keeps one line's height for rows that arrive later, as a first pick into empty
        // lists does, so it's made again once it has some.
        .id(model.visibleSections.isEmpty)
        .contextMenu(forSelectionType: String.self) { keys in
            // The Pull Request menu's commands, on the row clicked, which may not be the one selected.
            if let pull = model.sections.flatMap(\.pulls).first(where: { keys.contains($0.key) }) {
                CommandMenuContent(spot: .pullRequest, context: CommandContext(model: model, row: pull), rowMenu: true)
            }
        }
        .searchable(text: $model.search, tokens: Bindable(model.lists).tokens, isPresented: $model.searchFocused,
                    placement: .sidebar, prompt: "Search or filter: repo:, author:, is:…") { TokenLabel(token: $0) }
        .searchSuggestions { FilterSuggestions(model: model) }
        // A filter typed whole becomes a token, as the GPUI app's filter bar makes a pill.
        .onChange(of: model.search) { model.absorbTokens() }
        .onChange(of: model.lists.tokens) { old, _ in model.tokensChanged(from: old) }
        .onSubmit(of: .search) { model.absorbTokens(all: true) }
        // Delete dismisses the selected row and ⌘C copies its link, as they act on a selection anywhere on the Mac.
        .onDeleteCommand { dismissSelected() }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            dismissSelected()
            return .handled
        }
        .onCopyCommand {
            guard let pull = model.pull else { return [] }
            return [NSItemProvider(object: pull.url as NSString)]
        }
        .navigationTitle(model.listTitle)
        // What the lists are doing goes in a bar under them: the toolbar over a column this narrow has no room for it.
        .safeAreaInset(edge: .bottom, spacing: 0) { QueueStatus(model: model) }
        .overlay {
            if let error = model.error {
                ContentUnavailableView("Couldn’t Read the Lists", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else if model.visibleSections.isEmpty && !model.filterText.isEmpty {
                ContentUnavailableView.search(text: model.filterText)
            }
        }
    }
}

/// The bar under the lists: the step a refresh is on, or what triage last said, or how many are listed; when they
/// were last fetched, and a warning when an Account didn't answer.
struct QueueStatus: View {
    let model: AppModel

    var body: some View {
        let fetch = model.fetch
        let line = fetch.line ?? model.triage.said
            ?? QueueList.counted(model.visibleSections.reduce(0) { $0 + $1.pulls.count })
        HStack(spacing: 6) {
            if fetch.refreshing { ProgressView().controlSize(.mini) }
            Text(line)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(line)
            Spacer(minLength: 8)
            if !fetch.problems.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help(fetch.problems.joined(separator: "\n"))
                    .accessibilityLabel("Not every Account answered")
            }
            if !fetch.refreshing, let last = fetch.last {
                // Room permitting: the count matters more than the time.
                ViewThatFits {
                    Text("Updated \(last.formatted(date: .omitted, time: .shortened))")
                    EmptyView()
                }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

extension QueueList {
    /// The status bar's count, one or many.
    static func counted(_ rows: Int) -> String { rows == 1 ? "1 pull request" : "\(rows) pull requests" }

    fileprivate func dismissSelected() {
        AppCommands.run("pull.dismiss", model)
    }

    /// Runs a command on `pull`, the row swiped, rather than the one selected.
    fileprivate func run(_ id: String, on pull: PullRow) {
        AppCommands.command(id)?.perform(in: CommandContext(model: model, row: pull))
    }
}

struct PullRowView: View {
    let pull: PullRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Group {
                if pull.state == .open { CheckMark(state: pull.checks) } else { PullStateMark(state: pull.state) }
            }
            .frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(pull.title).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(Date(timeIntervalSince1970: TimeInterval(pull.activity)),
                         format: .relative(presentation: .numeric, unitsStyle: .narrow))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Text(verbatim: "\(pull.repo) #\(pull.number) · \(pull.author)")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    Text(pull.reason)
                        .font(.callout)
                        .foregroundStyle(pull.changed ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                    if pull.findings > 0 {
                        Text("\(pull.findings) Findings").font(.callout).foregroundStyle(.red)
                    }
                    ForEach(pull.labels.prefix(2), id: \.name) { LabelChip(label: $0) }
                    RowTriage(pull: pull)
                }
            }
        }
        .padding(.vertical, 3)
        // A list on the Mac otherwise gives a row the height of one line of text, and the rest is cut off.
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct CheckMark: View {
    let state: CheckState

    var body: some View {
        switch state {
        case .failing: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).help("Checks failing")
        case .pending: Image(systemName: "clock").foregroundStyle(.orange).help("Checks running")
        case .passing: Image(systemName: "checkmark.circle").foregroundStyle(.green).help("Checks passing")
        case .none: Color.clear.frame(height: 1)
        }
    }
}

struct LabelChip: View {
    let label: PullLabel

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(Color(rgb: label.rgb)).frame(width: 6, height: 6)
            Text(label.name).font(.caption).lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(.quaternary, in: .capsule)
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 0xff) / 255, green: Double((rgb >> 8) & 0xff) / 255,
            blue: Double(rgb & 0xff) / 255)
    }
}

func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

struct PullDetail: View {
    let model: AppModel
    let pull: PullRow
    @State private var said: [Said]?
    @State private var showsBots = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(pull.title).font(.title2).fontWeight(.semibold)
                HStack(spacing: 6) {
                    CheckMark(state: pull.checks).fixedSize()
                    Text(verbatim: "\(pull.repo) #\(pull.number) by \(pull.author)")
                    PullStateMark(state: pull.state, words: true)
                    if pull.conflicts {
                        Label("Conflicts", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }
                .foregroundStyle(.secondary)
                Text(verbatim: "\(pull.branch) → \(pull.base)")
                    .font(.callout.monospaced()).foregroundStyle(.secondary)
                if !pull.labels.isEmpty {
                    HStack { ForEach(pull.labels, id: \.name) { LabelChip(label: $0) } }
                }
                PullFacts(model: model, pull: pull)
                Divider()
                if pull.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("No description.").foregroundStyle(.secondary)
                } else {
                    MarkdownView(pull.body)
                }
                Conversation(said: said, showsBots: $showsBots)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .task(id: pull.key) { said = await model.conversation(pull) }
    }
}

/// Shares the selected pull request's address. It reads the selection itself, so the toolbar keeps one item.
struct PullShareLink: View {
    let model: AppModel

    var body: some View {
        let pull = model.pull
        ShareLink(item: pull.flatMap { URL(string: $0.url) } ?? URL(filePath: "/"), subject: Text(pull?.title ?? ""))
            .disabled(pull == nil)
    }
}

/// What was said on a pull request, as Red Pen last kept it. Bots' comments are folded away unless asked for.
struct Conversation: View {
    let said: [Said]?
    @Binding var showsBots: Bool

    var body: some View {
        let all = said ?? []
        let bots = all.filter(\.bot).count
        let shown = showsBots ? all : all.filter { !$0.bot }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Conversation").font(.headline)
                Spacer()
                if bots > 0 {
                    Toggle("Show \(bots) from bots", isOn: $showsBots).toggleStyle(.checkbox).font(.callout)
                }
            }
            .padding(.top, 16)
            if said == nil {
                Text("Not kept yet: the current Red Pen keeps a conversation once it’s been opened there.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if shown.isEmpty {
                Text("Nothing said yet.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(shown.indices, id: \.self) { index in
                SaidView(said: shown[index])
            }
        }
    }
}

struct SaidView: View {
    let said: Said

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(said.author).fontWeight(.semibold)
                switch said.kind {
                case .review(let verdict):
                    Text(verdict).font(.caption).padding(.horizontal, 6).padding(.vertical, 1)
                        .background(verdictColor(verdict).opacity(0.18), in: .capsule)
                case .inline(let path, let line):
                    Text(line.map { "\(path):\($0)" } ?? path).font(.caption.monospaced()).foregroundStyle(.secondary)
                case .reply:
                    EmptyView()
                }
                Spacer()
                Text(Date(timeIntervalSince1970: TimeInterval(said.at)), format: .relative(presentation: .named))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !said.body.isEmpty { MarkdownView(said.body) }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
        .opacity(said.bot ? 0.75 : 1)
    }

    private func verdictColor(_ verdict: String) -> Color {
        switch verdict {
        case "Approved": .green
        case "Changes requested": .red
        default: .secondary
        }
    }
}

struct FileList: View {
    @Bindable var model: AppModel

    var body: some View {
        if model.conflicts.shown(in: model) {
            ConflictList(model: model)
        } else {
            FileTree(model: model)
                .navigationTitle(model.changes?.subject.name ?? "Local Changes")
                .navigationSubtitle(model.changes.map { "against \($0.subject.base)" } ?? "")
        }
    }
}

struct ChangesDetail: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if model.conflicts.shown(in: model) {
                ConflictsPane(model: model)
            } else if let changes = model.changes, let folder = changes.folder, model.destination == .local(folder) {
                if changes.files.isEmpty {
                    ContentUnavailableView("No Changes", systemImage: "checkmark",
                                           description: Text("This branch matches \(changes.subject.base)."))
                } else {
                    ChangesPane(model: model, changes: changes)
                }
            } else if model.loading {
                ProgressView()
            } else {
                ContentUnavailableView("Couldn’t Read the Changes", systemImage: "exclamationmark.triangle",
                                       description: Text(model.error ?? ""))
            }
        }
        .toolbar {
            // View › Show or Hide the Tour, ⌥⌘I, as a toggle.
            Toggle("Tour", systemImage: "map", isOn: Binding(
                get: { model.showsTour }, set: { _ in AppCommands.run("changes.tour", model) }))
                .help("Show or hide the agent's tour of these changes")
            CommandButton(id: "local.reload", model: model, title: "Reload", symbol: "arrow.clockwise")
            CommandButton(id: "changes.review", model: model, title: "Send a Round", symbol: "paperplane")
                .help("Send your notes to the agent writing these changes (⌘Return)")
        }
        .sheet(isPresented: Bindable(model.rounds).composing) { RoundSheet(model: model, round: model.rounds) }
        // A clone stopped on a merge or a rebase shows its conflicts in place of its changes (`Conflicts.swift`).
        .task(id: ConflictsRead(destination: model.destination, version: model.changes?.version)) {
            if case .local(let folder) = model.destination { await model.readConflicts(folder) }
        }
    }
}
