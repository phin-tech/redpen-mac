import AppKit
import SwiftUI

/// The Agent panel: the conversation about the selected pull request, or about them all, and where you write to it.
struct AgentPanel: View {
    let model: AppModel
    @State private var slashAt = 0

    private var agent: AgentModel { model.agent }

    var body: some View {
        let topic = model.agentTopic
        let thread = agent.thread(topic)
        VStack(spacing: 0) {
            header(topic)
            Divider()
            FoundAppsBanner(setup: agent.setup, agentName: agent.agentName)
            AgentWorkBanner(model: model)
            if !agent.canStart {
                Label(
                    "REDPEN_BINARY isn’t set, so no agent can be started. Run the app with scripts/run, which sets it.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12))
            }
            AgentTranscript(thread: thread, starters: starters(topic)) { agent.ask($0, pull: model.pull) }
            Divider()
            composer(thread)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .task(id: topic) {
            // What `redpen review`, the specialists or a validator add to the conversation shows while it's open.
            await agent.setup.load()
            while !Task.isCancelled {
                await agent.readAgainIfChanged(topic)
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func header(_ topic: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(topic.flatMap { _ in model.pull?.title } ?? "All Pull Requests")
                    .font(.headline).lineLimit(1)
                Text(verbatim: "\(agent.agentName) · \(topic ?? "the whole queue")")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Picker("About", selection: Binding(get: { agent.aboutAll }, set: { agent.aboutAll = $0 })) {
                Text("This").tag(false)
                Text("All").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Talk about the selected pull request, or all of them (⌥⌘0)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// Prompts offered before anything's been said: those about what the panel is about.
    private func starters(_ topic: String?) -> [AgentPrompt] {
        agent.prompts.filter { ($0.scope == .queue) == (topic == nil) }.prefix(4).map { $0 }
    }

    /// The prompts whose `/` name starts with what's typed, while only a `/` word is.
    private func slashMatches(_ draft: String) -> [AgentPrompt] {
        guard draft.hasPrefix("/"), !draft.contains(where: \.isWhitespace) else { return [] }
        let typed = draft.dropFirst().lowercased()
        // The specialists' review isn't a prompt, a message to one agent, so it's listed after them.
        let specialists = AgentModel.specialistSlashes.map {
            AgentPrompt(command: $0.command, name: $0.name, slash: $0.slash, text: "", scope: .pull)
        }
        return (agent.prompts + specialists).filter { prompt in
            prompt.slash.hasPrefix(typed) && (prompt.scope == .queue || model.pull != nil)
        }
    }

    private func composer(_ thread: AgentThread) -> some View {
        let matches = slashMatches(thread.draft)
        let selected = matches.isEmpty ? 0 : min(slashAt, matches.count - 1)
        return VStack(alignment: .leading, spacing: 6) {
            if !matches.isEmpty {
                SlashMenu(prompts: matches, selected: selected) { choose($0, in: thread) }
            }
            HStack(alignment: .bottom, spacing: 6) {
                ComposerField(
                    text: Binding(get: { thread.draft }, set: { thread.draft = $0; slashAt = 0 }),
                    placeholder: agent.canStart ? "Ask \(agent.agentName)… (/ for prompts)" : "No agent to ask",
                    focusRequests: agent.focusRequests
                ) { key in
                    switch key {
                    case .send:
                        if !matches.isEmpty {
                            choose(matches[selected], in: thread)
                        } else {
                            send(thread)
                        }
                        return true
                    case .complete:
                        guard !matches.isEmpty else { return false }
                        thread.draft = "/\(matches[selected].slash)"
                        return true
                    case .up:
                        guard !matches.isEmpty else { return false }
                        slashAt = (selected + matches.count - 1) % matches.count
                        return true
                    case .down:
                        guard !matches.isEmpty else { return false }
                        slashAt = (selected + 1) % matches.count
                        return true
                    case .escape:
                        // A `/` being typed is put away first; then the keys leave the composer.
                        if !matches.isEmpty {
                            thread.draft = ""
                            return true
                        }
                        return false
                    }
                }
                .disabled(!agent.canStart)
                .padding(.horizontal, 2)
                .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)))
                if thread.busy {
                    Button("Stop", systemImage: "stop.circle.fill") { Task { await agent.stop(thread.topic) } }
                        .labelStyle(.iconOnly)
                        .help("Stop answering (⌘.)")
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill") { send(thread) }
                        .labelStyle(.iconOnly)
                        .disabled(!agent.canStart || thread.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Send (Return)")
                }
            }
            .buttonStyle(.borderless)
            .font(.title2)
        }
        .padding(8)
    }

    private func send(_ thread: AgentThread) {
        let text = thread.draft
        guard agent.canStart, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        thread.draft = ""
        agent.send(text, topic: thread.topic)
    }

    private func choose(_ prompt: AgentPrompt, in thread: AgentThread) {
        thread.draft = ""
        slashAt = 0
        if AgentModel.specialistSlashes.contains(where: { $0.command == prompt.command }) {
            AppCommands.run(prompt.command, model)
            return
        }
        agent.ask(prompt, pull: model.pull)
    }
}

/// What's been said, newest at the foot, followed as it grows.
private struct AgentTranscript: View {
    let thread: AgentThread
    let starters: [AgentPrompt]
    let ask: (AgentPrompt) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if thread.said.isEmpty && !thread.busy {
                        Empty(topic: thread.topic, starters: starters, ask: ask)
                    }
                    ForEach(items(thread.said)) { item in
                        switch item.kind {
                        case .one(let said):
                            SaidRow(said: said, thinking: thread.busy && item.last)
                        case .tools(let tools):
                            ToolRun(tools: tools, busy: thread.busy)
                        }
                    }
                    ForEach(thread.waiting.indices, id: \.self) { index in
                        Bubble(text: thread.waiting[index], waiting: true)
                    }
                    if thread.busy {
                        Working(said: thread.said.last, stopping: thread.stopping)
                    }
                    Color.clear.frame(height: 1).id(Self.end)
                }
                .padding(12)
            }
            .onChange(of: thread.revision) { proxy.scrollTo(Self.end, anchor: .bottom) }
            .onAppear { proxy.scrollTo(Self.end, anchor: .bottom) }
        }
    }

    private static let end = "end"

    struct Item: Identifiable {
        enum Kind { case one(AgentSaid), tools([AgentSaid]) }
        /// Its place in the conversation, which is only added to, so it names the same thing each time.
        let id: Int
        let kind: Kind
        let last: Bool
    }

    /// The conversation, with a run of tool calls as one item.
    private func items(_ said: [AgentSaid]) -> [Item] {
        var items: [Item] = []
        var index = 0
        while index < said.count {
            let run = said[index...].prefix { if case .tool = $0 { true } else { false } }.count
            if run > 1 {
                items.append(Item(id: index, kind: .tools(Array(said[index..<index + run])),
                                  last: index + run == said.count))
                index += run
            } else {
                items.append(Item(id: index, kind: .one(said[index]), last: index + 1 == said.count))
                index += 1
            }
        }
        return items
    }
}

private struct Empty: View {
    let topic: String?
    let starters: [AgentPrompt]
    let ask: (AgentPrompt) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(topic.map { "Ask about \($0): its changes, its risks, what to look at first." }
                 ?? "Ask about all your pull requests: what to review first, what’s waiting on you.")
                .foregroundStyle(.secondary)
            ForEach(starters, id: \.command) { prompt in
                Button { ask(prompt) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(prompt.name).fontWeight(.semibold)
                        Text(verbatim: "/\(prompt.slash)").font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1)))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct SaidRow: View {
    let said: AgentSaid
    /// It's the last thing said, while the agent's answering.
    let thinking: Bool

    var body: some View {
        switch said {
        case .you(let text):
            Bubble(text: text, waiting: false)
        case .agent(let text):
            MarkdownView(text)
        case .thought(let text):
            Folded(title: thinking ? "Thinking…" : "Thought") {
                Text(text).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
        case .tool:
            ToolLine(said: said, busy: thinking)
        case .failed(let why):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(why).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Color.red)
        }
    }
}

/// What you said, on the right; dashed while it waits its turn.
private struct Bubble: View {
    let text: String
    let waiting: Bool

    var body: some View {
        HStack {
            Spacer(minLength: 40)
            Text(text)
                .textSelection(.enabled)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(waiting ? Color.clear : Color.accentColor.opacity(0.16), in: .rect(cornerRadius: 10))
                .overlay {
                    if waiting {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary, style: .init(lineWidth: 1, dash: [4, 3]))
                    }
                }
                .foregroundStyle(waiting ? .secondary : .primary)
                .help(waiting ? "Waiting to send" : "")
        }
    }
}

/// A disclosure that starts folded, its title quiet.
private struct Folded<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @State private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            content.padding(.leading, 4).padding(.top, 2)
        } label: {
            Text(title).font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct ToolLine: View {
    let said: AgentSaid
    let busy: Bool

    var body: some View {
        if case .tool(_, let name, let label, let progress) = said {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Group {
                    switch progress {
                    case .running where busy: ProgressView().controlSize(.mini)
                    case .running: Image(systemName: "chevron.right")
                    case .done: Image(systemName: "checkmark")
                    case .failed: Image(systemName: "xmark").foregroundStyle(.red)
                    }
                }
                .frame(width: 12)
                Text(Self.line(name, label))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
            }
            .font(.callout.monospaced())
            .foregroundStyle(.secondary)
        }
    }

    /// A tool's name without the server it came through (`mcp__redpen__diff` is `diff`), and what it was given.
    static func line(_ name: String, _ label: String) -> String {
        let short = name.split(separator: "__").last.map(String.init) ?? name
        if short.isEmpty { return label }
        return label.isEmpty ? short : "\(short) · \(label)"
    }
}

/// Several tool calls in a row, as one line that opens to show each.
private struct ToolRun: View {
    let tools: [AgentSaid]
    let busy: Bool
    @State private var open = false

    var body: some View {
        let failed = tools.filter { if case .tool(_, _, _, .failed) = $0 { true } else { false } }.count
        let last: String = if case .tool(_, let name, let label, _) = tools.last! { ToolLine.line(name, label) } else { "" }
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(tools.indices, id: \.self) { ToolLine(said: tools[$0], busy: busy) }
            }
            .padding(.top, 2)
        } label: {
            HStack(spacing: 4) {
                Text("\(tools.count) tool calls")
                if failed > 0 { Text("· \(failed) failed").foregroundStyle(.red) }
                if !open {
                    Text(verbatim: "· \(last)").font(.callout.monospaced()).lineLimit(1).truncationMode(.tail)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}

/// While the agent answers, a line at the foot saying what it's doing.
private struct Working: View {
    let said: AgentSaid?
    let stopping: Bool

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(doing).lineLimit(1)
            Spacer()
            Text("⌘. stops").font(.caption)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    private var doing: String {
        if stopping { return "Stopping…" }
        return switch said {
        case .tool(_, let name, _, _): "Using \(ToolLine.line(name, ""))…"
        case .agent: "Writing…"
        default: "Thinking…"
        }
    }
}

/// The prompts a `/` being typed could be, the chosen one highlighted.
private struct SlashMenu: View {
    let prompts: [AgentPrompt]
    let selected: Int
    let choose: (AgentPrompt) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(prompts.indices, id: \.self) { index in
                let prompt = prompts[index]
                Button { choose(prompt) } label: {
                    HStack(spacing: 8) {
                        Text(verbatim: "/\(prompt.slash)").fontWeight(.semibold)
                        Text(prompt.name).foregroundStyle(index == selected ? .primary : .secondary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(index == selected ? Color.accentColor.opacity(0.2) : .clear, in: .rect(cornerRadius: 5))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.callout)
        .padding(4)
        .background(.background, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
    }
}

/// What the composer does with a key before the text does: Return sends, Tab completes a `/`, the arrows move in the
/// `/` menu, and Escape puts it away or leaves.
enum ComposerKey {
    case send, complete, up, down, escape
}

/// Where you write to the agent: a text view that grows to a few lines. Return sends, ⇧Return or ⌥Return is a new
/// line, and Escape gives up the keys.
struct ComposerField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusRequests: Int
    let onKey: (ComposerKey) -> Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        let view = ComposerTextView()
        view.delegate = context.coordinator
        view.coordinator = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: NSFont.systemFontSize)
        view.textContainerInset = NSSize(width: 4, height: 6)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.setAccessibilityLabel("Message to the agent")
        view.setAccessibilityIdentifier("agent-composer")
        scroll.documentView = view
        context.coordinator.lastFocus = focusRequests
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? ComposerTextView else { return }
        if view.string != text { view.string = text }
        view.placeholder = placeholder
        view.isEditable = isEnabled
        view.needsDisplay = true
        if context.coordinator.lastFocus != focusRequests {
            context.coordinator.lastFocus = focusRequests
            // The panel may only now be coming into the window.
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let view = nsView.documentView as? NSTextView, let layout = view.layoutManager,
              let container = view.textContainer
        else { return nil }
        let width = proposal.width ?? 240
        container.containerSize = NSSize(width: max(width - view.textContainerInset.width * 2, 20),
                                         height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let lines = max(layout.usedRect(for: container).height, NSFont.systemFont(ofSize: NSFont.systemFontSize).boundingRectForFont.height)
        // Up to about eight lines, then it scrolls.
        return CGSize(width: width, height: min(lines + view.textContainerInset.height * 2, 160))
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerField
        var lastFocus = 0

        init(_ parent: ComposerField) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            view.enclosingScrollView?.invalidateIntrinsicContentSize()
        }

        func key(_ key: ComposerKey) -> Bool { parent.onKey(key) }
    }
}

final class ComposerTextView: NSTextView {
    weak var coordinator: ComposerField.Coordinator?
    var placeholder = ""

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let plain = flags.isDisjoint(with: [.shift, .option, .command, .control])
        let key: ComposerKey? = switch event.keyCode {
        case 36 where plain, 76 where plain: .send
        case 48 where plain: .complete
        case 126 where plain: .up
        case 125 where plain: .down
        case 53: .escape
        default: nil
        }
        if let key, coordinator?.key(key) == true { return }
        if key == .escape {
            // The keys go back to the window, so the lists' own keys work again.
            window?.makeFirstResponder(nil)
            return
        }
        if event.keyCode == 36 || event.keyCode == 76, flags.contains(.shift) || flags.contains(.option) {
            insertNewlineIgnoringFieldEditor(nil)
            return
        }
        super.keyDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let origin = NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0),
                             y: textContainerInset.height)
        (placeholder as NSString).draw(at: origin, withAttributes: [
            .font: font ?? .systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: NSColor.placeholderTextColor,
        ])
    }
}
