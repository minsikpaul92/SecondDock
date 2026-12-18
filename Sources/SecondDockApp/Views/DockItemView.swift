import AppKit
import SecondDockCore
import SwiftUI

struct DockItemView: View {
    let item: DockItem
    let icon: NSImage
    let edge: DockEdge
    let iconSize: CGFloat
    let dotAllowance: CGFloat
    let onHover: (Bool, CGRect?) -> Void
    let onOpen: () -> Void
    let onQuit: () -> Void
    let onForceQuit: () -> Void
    let onRevealInFinder: () -> Void
    let onEmptyTrash: () -> Void

    @State private var isHovered = false

    private var dotSize: CGFloat {
        max(3.0, min(4.0, iconSize * 0.10))
    }

    var body: some View {
        ZStack {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize, height: iconSize)
                .scaleEffect(isHovered ? 1.15 : 1.0)
                .animation(.spring(response: 0.2, dampingFraction: 0.68), value: isHovered)

            if item.isRunning {
                runningIndicator
            }
        }
        .frame(
            width: edge.isHorizontal ? iconSize : iconSize + dotAllowance,
            height: edge.isHorizontal ? iconSize + dotAllowance : iconSize
        )
        .contentShape(Rectangle())
        .background(
            HoverTrackerRepresentable { hovering, screenRect in
                if isHovered != hovering {
                    isHovered = hovering
                }
                onHover(hovering, screenRect)
            }
        )
        .onTapGesture {
            onOpen()
        }
        .contextMenu {
            contextMenuItems
        }
    }

    @ViewBuilder
    private var runningIndicator: some View {
        let dot = Circle()
            .fill(Color.primary.opacity(0.88))
            .frame(width: dotSize, height: dotSize)

        switch edge {
        case .bottom:
            VStack {
                Spacer()
                dot
            }
        case .top:
            VStack {
                dot
                Spacer()
            }
        case .left:
            HStack {
                dot
                Spacer()
            }
        case .right:
            HStack {
                Spacer()
                dot
            }
        }
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        if item.kind == .trash {
            Button("휴지통 열기") {
                onOpen()
            }
            Divider()
            Button("휴지통 비우기...") {
                onEmptyTrash()
            }
        } else if item.isWebURL {
            Button("링크 열기") {
                onOpen()
            }
        } else {
            Button("열기") {
                onOpen()
            }
            Button("Finder에서 보기") {
                onRevealInFinder()
            }
            if item.isRunning && item.bundleIdentifier != nil {
                Divider()
                Button("종료") {
                    onQuit()
                }
                Button("강제 종료") {
                    onForceQuit()
                }
            }
        }
    }
}

/// Lightweight AppKit hover tracker that reports exact screen coordinates without GeometryReader overhead.
private struct HoverTrackerRepresentable: NSViewRepresentable {
    let onHover: (Bool, CGRect?) -> Void

    func makeNSView(context: Context) -> HoverTrackingNSView {
        let view = HoverTrackingNSView()
        view.onHover = onHover
        return view
    }

    func updateNSView(_ nsView: HoverTrackingNSView, context: Context) {
        nsView.onHover = onHover
    }
}

private final class HoverTrackingNSView: NSView {
    var onHover: ((Bool, CGRect?) -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        let rectInWindow = convert(bounds, to: nil)
        let screenRect = window?.convertToScreen(rectInWindow)
        onHover?(true, screenRect)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(false, nil)
    }
}
