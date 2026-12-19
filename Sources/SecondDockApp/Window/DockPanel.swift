import AppKit
import SecondDockCore
import SwiftUI

// SecondDock is an accessory app whose panel never becomes key, so NSApp is never active and the
// WindowServer ignores NSCursor.set() from it. This private connection property lifts that restriction.
@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSSetConnectionProperty")
private func CGSSetConnectionProperty(_ cid: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

@MainActor
final class DockPanel: NSPanel {
    var onDragStart: (() -> Void)?
    var onDragMove: ((CGPoint) -> Void)?
    var onDragEnd: ((CGPoint) -> Void)?

    var currentIconSizeProvider: (() -> CGFloat)?
    var onResizeHover: ((Bool, CGPoint) -> Void)? {
        didSet { resizeHandleView.onHoverEdge = onResizeHover }
    }
    var onResizeStart: ((CGPoint, CGFloat) -> Void)?
    var onResizeUpdate: ((CGFloat, CGPoint) -> Void)?
    var onResizeEnd: ((CGFloat) -> Void)?

    var currentEdge: DockEdge = .bottom {
        didSet {
            resizeHandleView.dockEdge = currentEdge
            updateResizeHandleConstraints()
            invalidateCursorRects(for: resizeHandleView)
        }
    }

    private let effectView: NSVisualEffectView
    private let resizeHandleView: ResizeEdgeHandleView
    private var resizeHandleConstraints: [NSLayoutConstraint] = []

    private var dragStartMouseLocation: CGPoint = .zero
    private var dragStartPanelOrigin: CGPoint = .zero
    private var isTrackingPotentialDrag = false
    private var isActivelyDragging = false
    private let dragThreshold: CGFloat = 6.0

    private var isResizing = false
    private var resizeStartMouse: CGPoint = .zero
    private var resizeStartIconSize: CGFloat = DockLayoutMetrics.defaultCustomIconSize
    private var lastResizedIconSize: CGFloat = DockLayoutMetrics.defaultCustomIconSize

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init<Content: View>(rootView: Content) {
        let effect = NSVisualEffectView(frame: .zero)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 15
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.75
        effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        self.effectView = effect

        let resizeHandle = ResizeEdgeHandleView(frame: .zero)
        resizeHandle.translatesAutoresizingMaskIntoConstraints = false
        self.resizeHandleView = resizeHandle

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 52),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true

        let cid = CGSMainConnectionID()
        _ = CGSSetConnectionProperty(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(hostingView)
        effect.addSubview(resizeHandle)

        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: effect.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: effect.bottomAnchor)
        ])

        contentView = effect
        updateResizeHandleConstraints()
    }

    func updateCornerRadius(for size: CGSize) {
        let thickness = min(size.width, size.height)
        effectView.layer?.cornerRadius = min(16, max(10, thickness * 0.28))
    }

    private func updateResizeHandleConstraints() {
        NSLayoutConstraint.deactivate(resizeHandleConstraints)
        let stripThickness: CGFloat = 9.0

        switch currentEdge {
        case .bottom:
            // Inner edge is top of the panel
            resizeHandleConstraints = [
                resizeHandleView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
                resizeHandleView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
                resizeHandleView.topAnchor.constraint(equalTo: effectView.topAnchor),
                resizeHandleView.heightAnchor.constraint(equalToConstant: stripThickness)
            ]
        case .top:
            // Inner edge is bottom of the panel
            resizeHandleConstraints = [
                resizeHandleView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
                resizeHandleView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
                resizeHandleView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
                resizeHandleView.heightAnchor.constraint(equalToConstant: stripThickness)
            ]
        case .left:
            // Inner edge is right of the panel
            resizeHandleConstraints = [
                resizeHandleView.topAnchor.constraint(equalTo: effectView.topAnchor),
                resizeHandleView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
                resizeHandleView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
                resizeHandleView.widthAnchor.constraint(equalToConstant: stripThickness)
            ]
        case .right:
            // Inner edge is left of the panel
            resizeHandleConstraints = [
                resizeHandleView.topAnchor.constraint(equalTo: effectView.topAnchor),
                resizeHandleView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
                resizeHandleView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
                resizeHandleView.widthAnchor.constraint(equalToConstant: stripThickness)
            ]
        }

        NSLayoutConstraint.activate(resizeHandleConstraints)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            let pointInEffect = effectView.convert(event.locationInWindow, from: nil)
            if resizeHandleView.frame.contains(pointInEffect) {
                isTrackingPotentialDrag = false
                isActivelyDragging = false
                isResizing = true
                resizeHandleView.setResizingActive(true)
                resizeStartMouse = NSEvent.mouseLocation
                resizeStartIconSize = currentIconSizeProvider?() ?? DockLayoutMetrics.defaultCustomIconSize
                lastResizedIconSize = resizeStartIconSize
                onResizeStart?(resizeStartMouse, resizeStartIconSize)
                return
            }

            dragStartMouseLocation = NSEvent.mouseLocation
            dragStartPanelOrigin = frame.origin
            isTrackingPotentialDrag = true
            isActivelyDragging = false
            super.sendEvent(event)

        case .leftMouseDragged:
            if isResizing {
                let current = NSEvent.mouseLocation
                let delta: CGFloat
                switch currentEdge {
                case .bottom:
                    delta = current.y - resizeStartMouse.y
                case .top:
                    delta = resizeStartMouse.y - current.y
                case .left:
                    delta = current.x - resizeStartMouse.x
                case .right:
                    delta = resizeStartMouse.x - current.x
                }
                let clamped = min(
                    max(resizeStartIconSize + delta, DockLayoutMetrics.minCustomIconSize),
                    DockLayoutMetrics.maxCustomIconSize
                )
                lastResizedIconSize = clamped
                resizeHandleView.resizeCursor().set()
                onResizeUpdate?(clamped, current)
                return
            }

            guard isTrackingPotentialDrag else {
                super.sendEvent(event)
                return
            }
            let current = NSEvent.mouseLocation
            let dx = current.x - dragStartMouseLocation.x
            let dy = current.y - dragStartMouseLocation.y

            if !isActivelyDragging && hypot(dx, dy) >= dragThreshold {
                isActivelyDragging = true
                NSCursor.closedHand.set()
                onDragStart?()
            }

            if isActivelyDragging {
                setFrameOrigin(NSPoint(x: dragStartPanelOrigin.x + dx, y: dragStartPanelOrigin.y + dy))
                onDragMove?(current)
            } else {
                super.sendEvent(event)
            }

        case .leftMouseUp:
            if isResizing {
                isResizing = false
                let pointInEffect = effectView.convert(event.locationInWindow, from: nil)
                let stillInside = resizeHandleView.frame.contains(pointInEffect)
                resizeHandleView.setResizingActive(false, keepHighlighted: stillInside)
                onResizeEnd?(lastResizedIconSize)
                return
            }

            if isActivelyDragging {
                isTrackingPotentialDrag = false
                isActivelyDragging = false
                NSCursor.arrow.set()
                onDragEnd?(NSEvent.mouseLocation)
                // Swallow mouseUp so SwiftUI buttons underneath don't trigger after a drag
                return
            }
            isTrackingPotentialDrag = false
            isActivelyDragging = false
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }
}

private final class ResizeEdgeHandleView: NSView {
    var dockEdge: DockEdge = .bottom {
        didSet { needsLayout = true }
    }
    var onHoverEdge: ((Bool, CGPoint) -> Void)?

    private var isResizingActive = false
    private let indicatorLayer = CALayer()
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        indicatorLayer.backgroundColor = NSColor.white.withAlphaComponent(0.82).cgColor
        indicatorLayer.cornerRadius = 1.25
        indicatorLayer.opacity = 0
        layer?.addSublayer(indicatorLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    func setResizingActive(_ active: Bool, keepHighlighted: Bool = false) {
        isResizingActive = active
        if active || keepHighlighted {
            indicatorLayer.opacity = 0.9
            resizeCursor().set()
        } else {
            indicatorLayer.opacity = 0.0
            NSCursor.arrow.set()
        }
    }

    func resizeCursor() -> NSCursor {
        dockEdge.isHorizontal ? .resizeUpDown : .resizeLeftRight
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let cornerInset: CGFloat = 14
        if dockEdge.isHorizontal {
            let width = max(24, bounds.width - cornerInset * 2)
            let y = dockEdge == .bottom ? bounds.height - 3.5 : 1.0
            indicatorLayer.frame = CGRect(
                x: cornerInset,
                y: y,
                width: width,
                height: 2.5
            )
        } else {
            let height = max(24, bounds.height - cornerInset * 2)
            let x = dockEdge == .left ? bounds.width - 3.5 : 1.0
            indicatorLayer.frame = CGRect(
                x: x,
                y: cornerInset,
                width: 2.5,
                height: height
            )
        }
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: resizeCursor())
    }

    override func cursorUpdate(with event: NSEvent) {
        resizeCursor().set()
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        indicatorLayer.opacity = 0.85
        resizeCursor().set()
        onHoverEdge?(true, NSEvent.mouseLocation)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard !isResizingActive else { return }
        indicatorLayer.opacity = 0.85
        resizeCursor().set()
        onHoverEdge?(true, NSEvent.mouseLocation)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard !isResizingActive else { return }
        indicatorLayer.opacity = 0.0
        NSCursor.arrow.set()
        onHoverEdge?(false, NSEvent.mouseLocation)
    }
}
