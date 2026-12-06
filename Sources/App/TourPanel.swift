import AppKit
import DottieKit
import SwiftUI

/// The agent's tour of the changes, in the inspector: what it's about, its diagram drawn by Dottie, and its stops,
/// each of which scrolls the diff to its lines.
struct TourPanel: View {
    let tour: TourView?
    /// For a pull request's tour, its threads and the agent asked in them; none for Local Changes'.
    var threads: TourThreads?
    let go: (TourStop) -> Void
    @State private var current: Int?

    var body: some View {
        if let tour {
            ScrollViewReader { proxy in
                List(selection: $current) {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(tour.title).font(.title3).fontWeight(.semibold)
                            Text(markdown(tour.summary)).foregroundStyle(.secondary)
                            Text("By \(tour.by)").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                        .selectionDisabled()
                        if let diagram = tour.diagram {
                            DiagramView(diagram: diagram) { stop in pick(stop - 1, in: tour, proxy: proxy) }
                                .selectionDisabled()
                        }
                        ForEach(tour.watchOut, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                                .selectionDisabled()
                        }
                    }
                    ForEach(chapters(of: tour), id: \.title) { chapter in
                        Section(chapter.title) {
                            ForEach(chapter.stops, id: \.self) { index in
                                StopRow(number: index + 1, stop: tour.stops[index]).tag(index)
                                if current == index, let threads {
                                    threads.view(UInt32(index)).selectionDisabled()
                                }
                            }
                        }
                    }
                }
                .onChange(of: current) { _, index in
                    if let index, tour.stops.indices.contains(index) { go(tour.stops[index]) }
                    threads?.thread.selectedStop = index.map { UInt32($0) }
                }
                .onChange(of: threads?.thread.selectedStop) { _, stop in
                    if let stop, Int(stop) != current { pick(Int(stop), in: tour, proxy: proxy) }
                }
                .task(id: tour.id) { await threads?.thread.read(tour.id) }
            }
        } else {
            ContentUnavailableView {
                Label("No Tour", systemImage: "map")
            } description: {
                Text("Ask your agent for one: it makes it with `redpen tour`, and it shows here.")
            } actions: {
                if let threads, threads.canAsk {
                    Button("Ask for a Tour") { threads.askForTour() }
                }
            }
        }
    }

    private func pick(_ index: Int, in tour: TourView, proxy: ScrollViewProxy) {
        guard tour.stops.indices.contains(index) else { return }
        current = index
        withAnimation { proxy.scrollTo(index, anchor: .center) }
    }

    private struct Chapter {
        var title: String
        var stops: [Int]
    }

    /// The stops under their chapters' headings, in order; stops before any chapter are under Stops.
    private func chapters(of tour: TourView) -> [Chapter] {
        var chapters: [Chapter] = []
        for (index, stop) in tour.stops.enumerated() {
            let title = stop.chapter ?? chapters.last?.title ?? "Stops"
            if chapters.last?.title == title {
                chapters[chapters.count - 1].stops.append(index)
            } else {
                chapters.append(Chapter(title: title, stops: [index]))
            }
        }
        return chapters
    }
}

struct StopRow: View {
    let number: Int
    let stop: TourStop

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .frame(width: 20, height: 20)
                .background(.tint.opacity(0.18), in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                Text(stop.title).fontWeight(.medium)
                Text(location).font(.caption.monospaced()).foregroundStyle(.secondary)
                Text(markdown(stop.body)).font(.callout).foregroundStyle(.secondary).lineLimit(4)
                if let warning = stop.watchOut {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private var location: String {
        guard let line = stop.line else { return stop.path }
        return "\(stop.path):\(line)"
    }
}

private func markdown(_ text: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
}

/// A tour's diagram, laid out and drawn by Dottie in its hand-drawn style. A box that names a stop goes to it.
struct DiagramView: View {
    let diagram: TourDiagram
    let go: (Int) -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let drawing = DiagramDrawing(diagram)
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                Canvas { context, size in
                    context.withCGContext { cg in
                        drawing.draw(in: cg, size: size, dark: colorScheme == .dark)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { point in
                    if let stop = drawing.stop(at: point, size: geometry.size) { go(stop) }
                }
            }
            .aspectRatio(drawing.aspect, contentMode: .fit)
            if let caption = diagram.caption {
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(diagram.caption ?? "Diagram of the changes")
    }
}

/// A Dottie page made from a tour's diagram, and where each box that names a stop ended up.
struct DiagramDrawing {
    private var document = DottieDocument()
    private var stops: [(frame: CGRect, stop: Int)] = []
    private let bounds: CGRect

    init(_ diagram: TourDiagram) {
        let nodes = diagram.nodes.map { node in
            DiagramOps.NodeSpec(
                key: node.id, text: [node.label, node.detail].compactMap(\.self).joined(separator: "\n"),
                fill: node.change.fill)
        }
        let edges = diagram.edges.map { edge in
            var look = DiagramOps.Look()
            if edge.dashed { look.dash = .dashed }
            return DiagramOps.EdgeSpec(from: edge.from, to: edge.to, label: edge.label, look: look)
        }
        let ids = (try? DiagramOps.build(&document, nodes: nodes, edges: edges, direction: .leftToRight)) ?? [:]
        let index = document.elementIndex
        stops = diagram.nodes.compactMap { node in
            guard let stop = node.stop, let id = ids[node.id], let element = index[id] else { return nil }
            return (element.frame, Int(stop))
        }
        bounds = Exporter.bounds(of: document, padding: 12)
    }

    var aspect: CGFloat { bounds.height > 0 ? bounds.width / bounds.height : 2 }

    private func scale(for size: CGSize) -> CGFloat {
        min(size.width / max(bounds.width, 1), size.height / max(bounds.height, 1))
    }

    func draw(in context: CGContext, size: CGSize, dark: Bool) {
        let scale = scale(for: size)
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        let ink = dark ? RGBA(r: 0.92, g: 0.92, b: 0.94) : RGBA(r: 0.12, g: 0.12, b: 0.13)
        Renderer.draw(document, in: context, ink: ink)
        context.restoreGState()
    }

    func stop(at point: CGPoint, size: CGSize) -> Int? {
        let scale = scale(for: size)
        let model = CGPoint(x: point.x / scale + bounds.minX, y: point.y / scale + bounds.minY)
        return stops.first { $0.frame.contains(model) }?.stop
    }
}

extension NodeChange {
    /// What a box is filled with: green for what's new, amber for what's changed, red for what's gone.
    var fill: RGBA? {
        switch self {
        case .context: nil
        case .added: RGBA(r: 0.20, g: 0.70, b: 0.35, a: 0.30)
        case .changed: RGBA(r: 0.95, g: 0.65, b: 0.10, a: 0.30)
        case .removed: RGBA(r: 0.90, g: 0.25, b: 0.25, a: 0.30)
        }
    }
}
