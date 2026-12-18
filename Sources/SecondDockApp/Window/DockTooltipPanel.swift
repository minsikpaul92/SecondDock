import AppKit
import Foundation
import SecondDockCore

@MainActor
final class DockTooltipPanel {
    private let panel: NSPanel
    private let visualEffect: NSVisualEffectView
    private let label: NSTextField

    init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 28),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        let effect = NSVisualEffectView(frame: .zero)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 8
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.5
        effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor

        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        effect.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -10),
            label.topAnchor.constraint(equalTo: effect.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -4)
        ])

        panel.contentView = effect
        self.panel = panel
        self.visualEffect = effect
        self.label = label
    }

    func show(text: String, anchorRectInScreen: CGRect, dockEdge: DockEdge, screenVisibleFrame: CGRect?) {
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.stringValue = text
        label.sizeToFit()

        let size = CGSize(
            width: ceil(label.intrinsicContentSize.width) + 20,
            height: ceil(label.intrinsicContentSize.height) + 8
        )
        let gap: CGFloat = 10

        var origin: CGPoint
        switch dockEdge {
        case .bottom:
            origin = CGPoint(
                x: anchorRectInScreen.midX - size.width / 2,
                y: anchorRectInScreen.maxY + gap
            )
        case .top:
            origin = CGPoint(
                x: anchorRectInScreen.midX - size.width / 2,
                y: anchorRectInScreen.minY - size.height - gap
            )
        case .left:
            origin = CGPoint(
                x: anchorRectInScreen.maxX + gap,
                y: anchorRectInScreen.midY - size.height / 2
            )
        case .right:
            origin = CGPoint(
                x: anchorRectInScreen.minX - size.width - gap,
                y: anchorRectInScreen.midY - size.height / 2
            )
        }

        if let vf = screenVisibleFrame {
            origin.x = min(max(origin.x, vf.minX + 6), vf.maxX - size.width - 6)
            origin.y = min(max(origin.y, vf.minY + 6), vf.maxY - size.height - 6)
        }

        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    func showResizeIndicator(
        edge: DockEdge,
        cursorInScreen: CGPoint,
        liveSize: CGFloat?,
        screenVisibleFrame: CGRect?
    ) {
        let arrow = edge.isHorizontal ? "↕" : "↔"
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        if let liveSize {
            label.stringValue = "\(arrow) \(Int(liveSize.rounded()))pt"
        } else {
            label.stringValue = arrow
        }
        label.sizeToFit()

        let size = CGSize(
            width: max(28, ceil(label.intrinsicContentSize.width) + 16),
            height: max(24, ceil(label.intrinsicContentSize.height) + 6)
        )
        let gap: CGFloat = 14

        var origin: CGPoint
        switch edge {
        case .bottom:
            origin = CGPoint(x: cursorInScreen.x - size.width / 2, y: cursorInScreen.y + gap)
        case .top:
            origin = CGPoint(x: cursorInScreen.x - size.width / 2, y: cursorInScreen.y - size.height - gap)
        case .left:
            origin = CGPoint(x: cursorInScreen.x + gap, y: cursorInScreen.y - size.height / 2)
        case .right:
            origin = CGPoint(x: cursorInScreen.x - size.width - gap, y: cursorInScreen.y - size.height / 2)
        }

        if let vf = screenVisibleFrame {
            origin.x = min(max(origin.x, vf.minX + 6), vf.maxX - size.width - 6)
            origin.y = min(max(origin.y, vf.minY + 6), vf.maxY - size.height - 6)
        }

        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}
