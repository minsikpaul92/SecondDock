import AppKit
import Foundation

@MainActor
final class SnapPreviewOverlay {
    private let panel: NSPanel
    private let boxView: NSView
    private let badgeField: NSTextField

    init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        let boxView = NSView(frame: .zero)
        boxView.wantsLayer = true
        boxView.layer?.cornerRadius = 18
        boxView.layer?.borderWidth = 2.0
        boxView.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
        boxView.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor

        let badgeField = NSTextField(labelWithString: "기본 Dock 위치는 제외됨")
        badgeField.font = .systemFont(ofSize: 11, weight: .semibold)
        badgeField.textColor = .white
        badgeField.backgroundColor = NSColor.systemRed.withAlphaComponent(0.85)
        badgeField.drawsBackground = true
        badgeField.alignment = .center
        badgeField.isHidden = true
        badgeField.wantsLayer = true
        badgeField.layer?.cornerRadius = 6
        badgeField.layer?.masksToBounds = true
        badgeField.translatesAutoresizingMaskIntoConstraints = false

        boxView.addSubview(badgeField)
        NSLayoutConstraint.activate([
            badgeField.centerXAnchor.constraint(equalTo: boxView.centerXAnchor),
            badgeField.centerYAnchor.constraint(equalTo: boxView.centerYAnchor),
            badgeField.widthAnchor.constraint(greaterThanOrEqualToConstant: 136),
            badgeField.heightAnchor.constraint(equalToConstant: 22)
        ])

        panel.contentView = boxView
        self.panel = panel
        self.boxView = boxView
        self.badgeField = badgeField
    }

    func show(frame: CGRect, isForbiddenWarning: Bool) {
        if isForbiddenWarning {
            boxView.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.22).cgColor
            boxView.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.9).cgColor
            badgeField.isHidden = false
        } else {
            boxView.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
            boxView.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.88).cgColor
            badgeField.isHidden = true
        }
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}
