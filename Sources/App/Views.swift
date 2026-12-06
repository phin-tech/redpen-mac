import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 300)
        } content: {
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
        } detail: {
            if case .local = model.destination {
                ChangesDetail(model: model)
            } else {
                Group {
                    if let pull = model.pull {
                        PullDetail(model: model, pull: pull)
                    } else {
                        ContentUnavailableView(
                            "No Pull Request Selected", systemImage: "arrow.triangle.pull",
                            description: Text("Choose one from the list."))
                    }
                }
                .inspector(isPresented: Bindable(model.agent).shown) {
                    AgentPanel(model: model).inspectorColumnWidth(min: 300, ideal: 380, max: 600)
                }
            }
        }
        .focusedSceneValue(\.selectedPull, model.pull)
        .toolbar { FetchStatus(model: model) }
        .task { await model.reload() }
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in model.undoManager = manager }
        .task(id: model.destination) {
            if case .local(let folder) = model.destination { await model.loadChanges(folder) }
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
            Section("Local Changes") {
                ForEach(model.folders, id: \.self) { folder in
                    Label(URL(filePath: folder).lastPathComponent, systemImage: "folder")
                        .help(folder)
                        .tag(Destination.local(folder))
                }
                Button("Open Folder…", systemImage: "plus") { model.chooseFolder() }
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
            ForEach(model.visibleSections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.pulls, id: \.key) { pull in
                        PullRowView(pull: pull)
                            .tag(pull.key)
                            .swipeActions(edge: .trailing) {
                                Button("Dismiss", systemImage: "checkmark") {
                                    Task { await model.hold(pull, nil) }
                                }
                                .tint(.green)
                                Button("Snooze", systemImage: "moon.zzz") {
                                    Task { await model.hold(pull, .tomorrow) }
                                }
                                .tint(.indigo)
                            }
                    }
                }
            }
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: String.self) { keys in
            if let pull = model.sections.flatMap(\.pulls).first(where: { keys.contains($0.key) }) {
                PullActions(pull: pull)
                Divider()
                HoldActions(model: model, pull: pull)
            }
        }
        .searchable(text: $model.search, isPresented: $model.searchFocused, placement: .sidebar, prompt: "Search")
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
        .navigationTitle(model.place.title)
        .navigationSubtitle(model.fetch.line ?? "\(model.visibleSections.reduce(0) { $0 + $1.pulls.count }) pull requests")
        .overlay {
            if let error = model.error {
                ContentUnavailableView("Couldn’t Read the Lists", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else if model.visibleSections.isEmpty && !model.search.isEmpty {
                ContentUnavailableView.search(text: model.search)
            }
        }
    }
}

extension QueueList {
    fileprivate func dismissSelected() {
        if let pull = model.pull { Task { await model.hold(pull, nil) } }
    }
}

struct PullRowView: View {
    let pull: PullRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            CheckMark(state: pull.checks)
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

struct PullActions: View {
    let pull: PullRow?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open in Browser", systemImage: "safari") {
            if let pull, let url = URL(string: pull.url) { openURL(url) }
        }
        .keyboardShortcut("o", modifiers: [.command, .option])
        .disabled(pull == nil)
        Button("Copy Link", systemImage: "link") {
            if let pull { copy(pull.url) }
        }
        .disabled(pull == nil)
        Button("Copy Branch Name", systemImage: "arrow.triangle.branch") {
            if let pull { copy(pull.branch) }
        }
        .keyboardShortcut("c", modifiers: [.command, .shift])
        .disabled(pull == nil)
        // What this app can't do yet, the current one can.
        Button("Open in Red Pen", systemImage: "arrow.up.forward.app") {
            let allowed = CharacterSet.alphanumerics
            if let pull, let escaped = pull.url.addingPercentEncoding(withAllowedCharacters: allowed),
               let url = URL(string: "redpen:pull/\(escaped)") {
                openURL(url)
            }
        }
        .disabled(pull == nil)
    }
}

func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// Snooze and Dismiss, in the row's menu and the Pull Request menu.
struct HoldActions: View {
    let model: AppModel
    let pull: PullRow?

    var body: some View {
        Menu("Snooze", systemImage: "moon.zzz") {
            Button("For 3 Hours") { hold(.later) }
                .keyboardShortcut("1", modifiers: [.command, .option])
            Button("Until Tomorrow") { hold(.tomorrow) }
                .keyboardShortcut("2", modifiers: [.command, .option])
            Button("Until Monday") { hold(.monday) }
                .keyboardShortcut("3", modifiers: [.command, .option])
        }
        .disabled(pull == nil)
        Button("Dismiss Until Something Happens", systemImage: "checkmark") { hold(nil) }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(pull == nil)
    }

    private func hold(_ snooze: Snooze?) {
        guard let pull else { return }
        Task { await model.hold(pull, snooze) }
    }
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
        .toolbar {
            ToolbarItemGroup {
                Button("Open in Browser", systemImage: "safari") {
                    if let url = URL(string: pull.url) { NSWorkspace.shared.open(url) }
                }
                if let url = URL(string: pull.url) {
                    ShareLink(item: url, subject: Text(pull.title))
                }
            }
        }
        .task(id: pull.key) { said = await model.conversation(pull) }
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
        List(selection: $model.jumpToFile) {
            ForEach(model.changes?.files ?? [], id: \.path) { file in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(URL(filePath: file.path).lastPathComponent).lineLimit(1)
                        Text((file.path as NSString).deletingLastPathComponent)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                    Spacer()
                    Text("+\(file.added)").foregroundStyle(.green).monospacedDigit()
                    Text("−\(file.removed)").foregroundStyle(.red).monospacedDigit()
                }
                .font(.callout)
                .tag(file.path)
            }
        }
        .listStyle(.inset)
        .navigationTitle(model.changes?.local.name ?? "Local Changes")
        .navigationSubtitle(model.changes.map { "against \($0.local.base)" } ?? "")
    }
}

struct ChangesDetail: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if let changes = model.changes, case .local(changes.folder) = model.destination {
                if changes.files.isEmpty {
                    ContentUnavailableView("No Changes", systemImage: "checkmark",
                                           description: Text("This branch matches \(changes.local.base)."))
                } else {
                    DiffView(changes: changes, jumpToFile: $model.jumpToFile, jumpToLine: $model.jumpToLine) {
                        path, line, body in
                        Task { await model.addNote(path: path, line: line, body: body) }
                    }
                    .inspector(isPresented: $model.showsTour) {
                        TourPanel(tour: changes.tour) { model.go(to: $0) }
                            .inspectorColumnWidth(min: 300, ideal: 380, max: 560)
                    }
                }
            } else if model.loading {
                ProgressView()
            } else {
                ContentUnavailableView("Couldn’t Read the Changes", systemImage: "exclamationmark.triangle",
                                       description: Text(model.error ?? ""))
            }
        }
        .toolbar {
            Toggle("Tour", systemImage: "map", isOn: $model.showsTour)
                // The inspector's own key on the Mac.
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help("Show or hide the agent's tour of these changes")
            Button("Reload", systemImage: "arrow.clockwise") {
                if case .local(let folder) = model.destination {
                    Task { await model.loadChanges(folder) }
                }
            }
        }
    }
}
