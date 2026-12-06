import AppKit
import SwiftUI

/// The changes as one AppKit table: only the rows on screen have views, and a line draws itself, so a diff of tens of
/// thousands of lines scrolls like a short one. Notes and the box for writing one are rows under their lines.
struct DiffView: NSViewRepresentable {
    let changes: Changes
    @Binding var jumpToFile: String?
    @Binding var jumpToLine: LinePlace?
    let addNote: (_ path: String, _ line: DiffLine, _ body: String) -> Void

    func makeCoordinator() -> DiffController { DiffController() }

    func makeNSView(context: Context) -> NSScrollView { context.coordinator.scrollView }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let controller = context.coordinator
        controller.addNote = addNote
        controller.show(changes)
        if let path = jumpToFile {
            controller.jump(to: path)
            // Choosing the same file again should go there again.
            DispatchQueue.main.async { jumpToFile = nil }
        }
        if let place = jumpToLine {
            controller.jump(to: place)
            DispatchQueue.main.async { jumpToLine = nil }
        }
    }
}

enum DiffRow {
    case file(DiffFile)
    case line(path: String, DiffLine)
    case note(DiffNote)
    case composer(path: String, DiffLine)
}

@MainActor enum Metrics {
    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let character = ("0" as NSString).size(withAttributes: [.font: font]).width
    static let line: CGFloat = 18
    static let file: CGFloat = 34
    static let gutter: CGFloat = 96
    static let noteWidth: CGFloat = 620
    static let composer: CGFloat = 112
}

@MainActor final class DiffController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scrollView = NSScrollView()
    private let table = DiffTable()
    private let column = NSTableColumn(identifier: .init("diff"))
    private var rows: [DiffRow] = []
    private var shown: (folder: String, version: Int)?
    private var contentWidth: CGFloat = 0
    var addNote: (String, DiffLine, String) -> Void = { _, _, _ in }

    override init() {
        super.init()
        column.resizingMask = []
        table.addTableColumn(column)
        table.headerView = nil
        table.intercellSpacing = .zero
        table.style = .plain
        table.allowsMultipleSelection = true
        table.backgroundColor = .textBackgroundColor
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(noteClicked)
        table.noteOnSelection = { [weak self] in
            guard let self else { return }
            compose(at: table.selectedRow)
        }
        table.copyLines = { [weak self] in self?.copySelection() }
        let menu = NSMenu()
        menu.addItem(withTitle: "Add Note", action: #selector(noteClicked), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Copy Lines", action: #selector(copyClicked), keyEquivalent: "").target = self
        table.menu = menu
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
    }

    func show(_ changes: Changes) {
        if let shown, shown == (changes.folder, changes.version) { return }
        let started = ContinuousClock.now
        let samePlace = shown?.folder == changes.folder
        let origin = scrollView.contentView.bounds.origin
        shown = (changes.folder, changes.version)
        rows = []
        var longest = 0
        var unplaced = Dictionary(grouping: changes.notes, by: \.path)
        for file in changes.files {
            rows.append(.file(file))
            for line in file.lines {
                rows.append(.line(path: file.path, line))
                longest = max(longest, line.text.utf16.count)
                let here = unplaced[file.path]?.filter { note in
                    (note.oldSide ? line.old : line.new) == note.line
                } ?? []
                if !here.isEmpty {
                    rows.append(contentsOf: here.map(DiffRow.note))
                    unplaced[file.path]?.removeAll { note in here.contains { $0.id == note.id } }
                }
            }
        }
        contentWidth = Metrics.gutter + CGFloat(longest + 4) * Metrics.character
        column.width = max(contentWidth, scrollView.contentSize.width)
        table.reloadData()
        if samePlace {
            scrollView.contentView.scroll(to: origin)
        } else {
            table.scrollRowToVisible(0)
        }
        DispatchQueue.main.async {
            let took = started.duration(to: .now)
            FileHandle.standardError.write(Data("table of \(self.rows.count) rows shown in \(took)\n".utf8))
        }
    }

    func jump(to path: String) {
        guard let row = rows.firstIndex(where: { if case .file(let file) = $0 { file.path == path } else { false } })
        else { return }
        let top = table.rect(ofRow: row).minY - scrollView.contentInsets.top
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: top))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Selects a line and puts it a third of the way down the view, so what leads up to it shows too.
    func jump(to place: LinePlace) {
        guard let row = rows.firstIndex(where: {
            guard case .line(let path, let line) = $0, path == place.path else { return false }
            return (place.oldSide ? line.old : line.new) == place.line && (place.oldSide ? line.new == nil : true)
        }) else { return jump(to: place.path) }
        table.selectRowIndexes([row], byExtendingSelection: false)
        let visible = scrollView.contentView.bounds.height
        let top = max(0, table.rect(ofRow: row).minY - visible / 3)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: top))
        }
        scrollView.reflectScrolledClipView(scrollView.contentView)
        table.window?.makeFirstResponder(table)
    }

    /// Opens the box for a note under the line at `row`.
    func compose(at row: Int) {
        guard rows.indices.contains(row), case .line(let path, let line) = rows[row], line.kind != .hunk else { return }
        closeComposer()
        guard let at = rows.firstIndex(where: {
            if case .line(let other, let candidate) = $0 {
                other == path && candidate.old == line.old && candidate.new == line.new && candidate.kind == line.kind
            } else { false }
        }) else { return }
        rows.insert(.composer(path: path, line), at: at + 1)
        table.insertRows(at: [at + 1], withAnimation: .slideDown)
        table.scrollRowToVisible(at + 1)
    }

    private func closeComposer() {
        guard let at = rows.firstIndex(where: { if case .composer = $0 { true } else { false } }) else { return }
        rows.remove(at: at)
        table.removeRows(at: [at], withAnimation: .slideUp)
        table.window?.makeFirstResponder(table)
    }

    @objc private func noteClicked() { compose(at: table.clickedRow) }

    @objc private func copyClicked() {
        if !table.selectedRowIndexes.contains(table.clickedRow), table.clickedRow >= 0 {
            table.selectRowIndexes([table.clickedRow], byExtendingSelection: false)
        }
        copySelection()
    }

    private func copySelection() {
        let text = table.selectedRowIndexes.compactMap { index -> String? in
            if case .line(_, let line) = rows[index] { line.text } else { nil }
        }
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text.joined(separator: "\n"), forType: .string)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .file: Metrics.file
        case .line: Metrics.line
        case .note(let note): NoteCell.height(of: note)
        case .composer: Metrics.composer
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .line = rows[row] { true } else { false }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .file(let file):
            let cell = reuse(FileCell.self, "file")
            cell.file = file
            return cell
        case .line(_, let line):
            let cell = reuse(LineCell.self, "line")
            cell.line = line
            return cell
        case .note(let note):
            return Visible(NoteCell(note: note)) { [weak self] in self?.scrollView.contentSize.width ?? 0 }
        case .composer(let path, let line):
            let composer = NSHostingView(rootView: Composer(
                save: { [weak self] body in
                    self?.closeComposer()
                    self?.addNote(path, line, body)
                },
                cancel: { [weak self] in self?.closeComposer() }))
            return Visible(composer) { [weak self] in self?.scrollView.contentSize.width ?? 0 }
        }
    }

    private func reuse<Cell: NSView>(_ type: Cell.Type, _ name: String) -> Cell {
        let identifier = NSUserInterfaceItemIdentifier(name)
        if let cell = table.makeView(withIdentifier: identifier, owner: nil) as? Cell { return cell }
        let cell = Cell()
        cell.identifier = identifier
        return cell
    }
}

/// A row as wide as the diff you can see rather than its longest line, so a note's words and the composer's buttons
/// aren't off to the right.
final class Visible: NSView {
    private let content: NSView
    private let width: () -> CGFloat

    init(_ content: NSView, width: @escaping () -> CGFloat) {
        self.content = content
        self.width = width
        super.init(frame: .zero)
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    override func layout() {
        super.layout()
        let visible = width()
        content.frame = NSRect(x: 0, y: 0, width: visible > 0 ? min(bounds.width, visible) : bounds.width,
                               height: bounds.height)
    }
}

final class DiffTable: NSTableView {
    var noteOnSelection: () -> Void = {}
    var copyLines: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "n" || event.keyCode == 36 {
            noteOnSelection()
        } else {
            super.keyDown(with: event)
        }
    }

    @objc func copy(_ sender: Any?) { copyLines() }
}

final class LineCell: NSView {
    var line: DiffLine? { didSet { needsDisplay = true; setAccessibilityLabel(line?.text) } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let line else { return }
        let background: NSColor? = switch line.kind {
        case .added: .systemGreen.withAlphaComponent(0.14)
        case .removed: .systemRed.withAlphaComponent(0.13)
        case .hunk: .systemBlue.withAlphaComponent(0.08)
        case .context: nil
        }
        if let background {
            background.setFill()
            bounds.fill(using: .sourceOver)
        }
        let numbers: [NSAttributedString.Key: Any] = [.font: Metrics.font, .foregroundColor: NSColor.tertiaryLabelColor]
        for (number, right) in [(line.old, CGFloat(40)), (line.new, 82)] {
            guard let number else { continue }
            let text = "\(number)" as NSString
            text.draw(at: NSPoint(x: right - text.size(withAttributes: numbers).width, y: 1), withAttributes: numbers)
        }
        let color: NSColor = line.kind == .hunk ? .secondaryLabelColor : .labelColor
        let text = NSMutableAttributedString(
            string: line.text, attributes: [.font: Metrics.font, .foregroundColor: color])
        for span in line.spans {
            let range = NSRange(location: Int(span.start), length: Int(span.length))
            if NSMaxRange(range) <= text.length {
                text.addAttribute(.foregroundColor, value: span.kind.color, range: range)
            }
        }
        let mark = switch line.kind {
        case .added: "+"
        case .removed: "−"
        default: ""
        }
        (mark as NSString).draw(at: NSPoint(x: Metrics.gutter - 8, y: 1), withAttributes: numbers)
        text.draw(at: NSPoint(x: Metrics.gutter + 4, y: 1))
    }
}

extension SpanKind {
    var color: NSColor {
        switch self {
        case .keyword: .systemPink
        case .string: .systemRed
        case .comment: .secondaryLabelColor
        case .type: .systemTeal
        case .function: .systemBlue
        case .constant: .systemPurple
        case .attribute: .systemOrange
        }
    }
}

final class FileCell: NSView {
    var file: DiffFile? { didSet { needsDisplay = true; setAccessibilityLabel(file?.path) } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let file else { return }
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        let path = NSAttributedString(string: file.path, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor,
        ])
        path.draw(at: NSPoint(x: 14, y: 9))
        let counts = NSMutableAttributedString(string: "+\(file.added)  ", attributes: [
            .font: Metrics.font, .foregroundColor: NSColor.systemGreen,
        ])
        counts.append(NSAttributedString(string: "−\(file.removed)", attributes: [
            .font: Metrics.font, .foregroundColor: NSColor.systemRed,
        ]))
        counts.draw(at: NSPoint(x: 26 + path.size().width, y: 9))
    }
}

/// A note under its line, as tall as its words.
final class NoteCell: NSView {
    private static let padding: CGFloat = 10

    private static func words(of note: DiffNote) -> NSAttributedString {
        let words = NSMutableAttributedString(string: "\(note.ink) · \(note.by)\n", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor,
        ])
        words.append(NSAttributedString(string: note.body, attributes: [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor,
        ]))
        return words
    }

    static func height(of note: DiffNote) -> CGFloat {
        let bounds = words(of: note).boundingRect(
            with: NSSize(width: Metrics.noteWidth - 2 * padding, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        return ceil(bounds.height) + 2 * padding + 10
    }

    private let note: DiffNote
    override var isFlipped: Bool { true }

    init(note: DiffNote) {
        self.note = note
        super.init(frame: .zero)
        setAccessibilityLabel("\(note.ink) by \(note.by): \(note.body)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    override func draw(_ dirtyRect: NSRect) {
        let card = NSRect(x: Metrics.gutter, y: 5, width: Metrics.noteWidth, height: bounds.height - 10)
        let shape = NSBezierPath(roundedRect: card, xRadius: 8, yRadius: 8)
        NSColor.controlBackgroundColor.setFill()
        shape.fill()
        let ink: NSColor = switch note.ink {
        case "Wrong", "Consider": .systemRed
        case "House note": .systemBlue
        default: .separatorColor
        }
        ink.setStroke()
        shape.stroke()
        Self.words(of: note).draw(
            with: card.insetBy(dx: Self.padding, dy: Self.padding),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
    }
}

struct Composer: View {
    let save: (String) -> Void
    let cancel: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            TextEditor(text: $text)
                .font(.body)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
            HStack {
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Add Note") { save(text) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, 6)
        .frame(width: Metrics.noteWidth)
        .padding(.leading, Metrics.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { focused = true }
    }
}
