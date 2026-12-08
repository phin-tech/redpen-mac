import AppKit
import SwiftUI

/// One icon action in the shared floating selection toolbar (`FloatingSelectionBar`).
struct SelectionAction: Identifiable {
    let id: String
    let symbol: String
    let help: String
    var tint: Color = .primary
    var dividerBefore = false
    let run: () -> Void
}

/// Shared Plannotator-style floating glass toolbar pill shown above highlighted text in both Plan Review and DiffView.
struct FloatingSelectionBar: View {
    let actions: [SelectionAction]
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(actions) { action in
                if action.dividerBefore {
                    Rectangle()
                        .fill(RedPenTheme.hairline)
                        .frame(width: 1, height: 16)
                        .padding(.horizontal, 3)
                }
                SelectionBarButton(symbol: action.symbol, tint: action.tint, help: action.help, run: action.run)
            }
            Rectangle()
                .fill(RedPenTheme.hairline)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 3)
            SelectionBarButton(symbol: "xmark", tint: .secondary, help: "Dismiss", run: onDismiss)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(RedPenTheme.hairline, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
    }
}

private struct SelectionBarButton: View {
    let symbol: String
    let tint: Color
    let help: String
    let run: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: run) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 28, height: 26)
                .background(
                    hovered ? Color.primary.opacity(0.09) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
    }
}

/// Hosts a `FloatingSelectionBar` as an AppKit subview floating above a selection rect in `DiffView`.
@MainActor final class SelectionBarHost {
    private var hostView: NSHostingView<FloatingSelectionBar>?

    func show(in container: NSView, above anchor: NSRect, visible: NSRect, actions: [SelectionAction], onDismiss: @escaping () -> Void) {
        hide()
        let bar = NSHostingView(rootView: FloatingSelectionBar(actions: actions, onDismiss: onDismiss))
        let size = bar.fittingSize
        let margin: CGFloat = 6
        var x = anchor.midX - size.width / 2
        x = max(visible.minX + 8, min(x, visible.maxX - size.width - 8))
        var y = anchor.minY - size.height - margin
        if y < visible.minY + 4 {
            y = anchor.maxY + margin
        }
        bar.frame = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        container.addSubview(bar)
        hostView = bar
    }

    func hide() {
        hostView?.removeFromSuperview()
        hostView = nil
    }
}
