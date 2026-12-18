import AppKit
import CoreGraphics
import Foundation
import SecondDockCore

@MainActor
final class DisplayManager {
    let viewModel: DockViewModel
    let syncService: DockSyncService
    let windowReservationManager: WindowReservationManager

    private let tooltipPanel: DockTooltipPanel
    private let previewOverlay: SnapPreviewOverlay
    private var dockPanel: DockPanel?

    private var screenObserverToken: NSObjectProtocol?
    private var screens: [ScreenDescriptor] = []
    private var forbiddenAnchor: DockAnchor?
    private var isResizingEdge = false
    private var isHoveringResizeEdge = false

    private let defaults = UserDefaults.standard
    private static let savedAnchorKey = "seconddock.savedAnchor"
    private static let iconSizeKey = "seconddock.iconSizePreset"
    private static let customIconSizeKey = "seconddock.customIconSize"

    init() {
        let initialCustomSize: CGFloat
        if UserDefaults.standard.object(forKey: Self.customIconSizeKey) != nil {
            let stored = UserDefaults.standard.double(forKey: Self.customIconSizeKey)
            initialCustomSize = min(
                max(CGFloat(stored), DockLayoutMetrics.minCustomIconSize),
                DockLayoutMetrics.maxCustomIconSize
            )
        } else if let legacyRaw = UserDefaults.standard.string(forKey: Self.iconSizeKey),
                  let legacyPreset = DockIconSizePreset(rawValue: legacyRaw) {
            initialCustomSize = legacyPreset.pointSize
        } else {
            initialCustomSize = DockLayoutMetrics.defaultCustomIconSize
        }

        let syncService = DockSyncService()
        let windowReservationManager = WindowReservationManager()
        let viewModel = DockViewModel(trashURL: syncService.trashURL, customIconSize: initialCustomSize)
        viewModel.isWindowReservationEnabled = windowReservationManager.isEnabled
        viewModel.hasAccessibilityPermission = windowReservationManager.hasAccessibilityPermission

        self.syncService = syncService
        self.windowReservationManager = windowReservationManager
        self.viewModel = viewModel
        self.tooltipPanel = DockTooltipPanel()
        self.previewOverlay = SnapPreviewOverlay()

        windowReservationManager.onStatusChanged = { [weak self] in
            self?.refreshPermissionStatus()
        }

        let rootView = DockView(
            viewModel: viewModel,
            iconCache: syncService.iconCache,
            onHoverItem: { [weak self] item, screenRect in
                self?.handleHover(item: item, screenRect: screenRect)
            },
            onOpenItem: { [weak self] item in
                self?.tooltipPanel.hide()
                DockActionHandler.open(item)
            },
            onQuitItem: { item in
                DockActionHandler.quit(item, force: false)
            },
            onForceQuitItem: { item in
                DockActionHandler.quit(item, force: true)
            },
            onRevealInFinder: { item in
                DockActionHandler.revealInFinder(item)
            },
            onEmptyTrash: {
                DockActionHandler.emptyTrash()
            },
            onSyncNow: { [weak self] in
                self?.syncNow()
            },
            onResetPosition: { [weak self] in
                self?.resetPosition()
            },
            onToggleWindowReservation: { [weak self] in
                self?.toggleWindowReservation()
            },
            onRequestAccessibility: { [weak self] in
                self?.requestAccessibilityPermission()
            },
            onQuitSecondDock: {
                NSApp.terminate(nil)
            }
        )

        let panel = DockPanel(rootView: rootView)
        panel.onDragStart = { [weak self] in
            self?.handleDragStart()
        }
        panel.onDragMove = { [weak self] cursor in
            self?.handleDragMove(cursor: cursor)
        }
        panel.onDragEnd = { [weak self] cursor in
            self?.handleDragEnd(cursor: cursor)
        }
        panel.currentIconSizeProvider = { [weak self] in
            self?.viewModel.customIconSize ?? DockLayoutMetrics.defaultCustomIconSize
        }
        panel.onResizeHover = { [weak self] hovering, cursor in
            self?.handleResizeHover(hovering: hovering, cursor: cursor)
        }
        panel.onResizeStart = { [weak self] cursor, initialSize in
            self?.handleResizeStart(cursor: cursor, initialSize: initialSize)
        }
        panel.onResizeUpdate = { [weak self] newSize, cursor in
            self?.handleResizeUpdate(iconSize: newSize, cursor: cursor)
        }
        panel.onResizeEnd = { [weak self] finalSize in
            self?.handleResizeEnd(iconSize: finalSize)
        }
        self.dockPanel = panel

        syncService.onSnapshotUpdated = { [weak self] snapshot in
            guard let self else { return }
            self.viewModel.snapshot = snapshot
            self.recalculateDockedFrame(animated: false)
        }

        screenObserverToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDisplaysAndLayout()
            }
        }

        refreshDisplaysAndLayout()
    }

    deinit {
        if let token = screenObserverToken {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func shutdown() {
        if let token = screenObserverToken {
            NotificationCenter.default.removeObserver(token)
            screenObserverToken = nil
        }
        windowReservationManager.stop()
        syncService.stop()
        tooltipPanel.hide()
        previewOverlay.hide()
        dockPanel?.orderOut(nil)
    }

    func refreshDisplaysAndLayout() {
        screens = Self.collectScreenDescriptors()
        refreshPermissionStatus()

        // Strict rule: never show on 1 or fewer monitors, and free watcher/cache/AX resources
        guard screens.count >= 2 else {
            hideForSingleMonitor()
            return
        }

        syncService.start()
        viewModel.snapshot = syncService.snapshot

        forbiddenAnchor = NativeDockDetector.detect(screens: screens, dockPlistURL: syncService.plistURL)
        viewModel.forbiddenAnchor = forbiddenAnchor

        let savedAnchor = loadSavedAnchor()
        guard let resolved = MagneticSnapEngine.resolveValidAnchor(
            preferred: savedAnchor,
            screens: screens,
            forbidden: forbiddenAnchor
        ) else {
            hideForSingleMonitor()
            return
        }

        let (anchor, screen) = resolved
        if anchor != savedAnchor {
            saveAnchor(anchor)
        }

        applyLayout(anchor: anchor, screen: screen, animated: false)
        dockPanel?.orderFrontRegardless()
    }

    func setIconSizePreset(_ preset: DockIconSizePreset) {
        commitResize(iconSize: preset.pointSize)
    }

    func toggleWindowReservation() {
        windowReservationManager.setEnabled(!windowReservationManager.isEnabled)
        refreshPermissionStatus()
        if windowReservationManager.isEnabled,
           let anchor = viewModel.currentAnchor,
           let screen = screens.first(where: { $0.displayUUID == anchor.displayUUID }) {
            updateWindowReservation(anchor: anchor, screen: screen, metrics: viewModel.metrics)
        }
    }

    func requestAccessibilityPermission() {
        windowReservationManager.requestAccessibilityPermission()
        refreshPermissionStatus()
    }

    func refreshPermissionStatus() {
        let wasTrusted = viewModel.hasAccessibilityPermission
        let isTrusted = windowReservationManager.hasAccessibilityPermission
        viewModel.isWindowReservationEnabled = windowReservationManager.isEnabled
        viewModel.hasAccessibilityPermission = isTrusted

        if !wasTrusted && isTrusted,
           windowReservationManager.isEnabled,
           screens.count >= 2,
           let anchor = viewModel.currentAnchor,
           let screen = screens.first(where: { $0.displayUUID == anchor.displayUUID }) {
            updateWindowReservation(anchor: anchor, screen: screen, metrics: viewModel.metrics)
        }
    }

    func resetPosition() {
        defaults.removeObject(forKey: Self.savedAnchorKey)
        refreshDisplaysAndLayout()
    }

    func syncNow() {
        guard screens.count >= 2 else { return }
        syncService.syncNow()
        recalculateDockedFrame(animated: false)
    }

    private func handleResizeHover(hovering: Bool, cursor: CGPoint) {
        isHoveringResizeEdge = hovering
        guard !viewModel.isDragging, !isResizingEdge else { return }
        if hovering {
            let currentScreenVF = viewModel.currentAnchor.flatMap { anchor in
                screens.first(where: { $0.displayUUID == anchor.displayUUID })?.visibleFrame
            }
            tooltipPanel.showResizeIndicator(
                edge: viewModel.edge,
                cursorInScreen: cursor,
                liveSize: nil,
                screenVisibleFrame: currentScreenVF
            )
        } else {
            tooltipPanel.hide()
        }
    }

    private func handleResizeStart(cursor: CGPoint, initialSize: CGFloat) {
        isResizingEdge = true
        let currentScreenVF = viewModel.currentAnchor.flatMap { anchor in
            screens.first(where: { $0.displayUUID == anchor.displayUUID })?.visibleFrame
        }
        tooltipPanel.showResizeIndicator(
            edge: viewModel.edge,
            cursorInScreen: cursor,
            liveSize: initialSize,
            screenVisibleFrame: currentScreenVF
        )
    }

    private func handleResizeUpdate(iconSize: CGFloat, cursor: CGPoint) {
        applyLiveResize(iconSize: iconSize)
        let currentScreenVF = viewModel.currentAnchor.flatMap { anchor in
            screens.first(where: { $0.displayUUID == anchor.displayUUID })?.visibleFrame
        }
        tooltipPanel.showResizeIndicator(
            edge: viewModel.edge,
            cursorInScreen: cursor,
            liveSize: viewModel.customIconSize,
            screenVisibleFrame: currentScreenVF
        )
    }

    private func handleResizeEnd(iconSize: CGFloat) {
        isResizingEdge = false
        isHoveringResizeEdge = false
        tooltipPanel.hide()
        commitResize(iconSize: iconSize)
    }

    private func applyLiveResize(iconSize: CGFloat) {
        viewModel.customIconSize = min(
            max(iconSize, DockLayoutMetrics.minCustomIconSize),
            DockLayoutMetrics.maxCustomIconSize
        )
        recalculateDockedFrame(animated: false, updateReservation: false)
    }

    private func commitResize(iconSize: CGFloat) {
        let clamped = min(
            max(iconSize, DockLayoutMetrics.minCustomIconSize),
            DockLayoutMetrics.maxCustomIconSize
        )
        viewModel.customIconSize = clamped
        defaults.set(Double(clamped), forKey: Self.customIconSizeKey)
        recalculateDockedFrame(animated: false, updateReservation: true)
    }

    private func hideForSingleMonitor() {
        windowReservationManager.stop()
        isResizingEdge = false
        isHoveringResizeEdge = false
        tooltipPanel.hide()
        previewOverlay.hide()
        dockPanel?.orderOut(nil)
        syncService.stop()
        viewModel.isActive = false
        viewModel.isDragging = false
        viewModel.currentAnchor = nil
        viewModel.statusText = "단독 화면 — 숨김"
    }

    private func recalculateDockedFrame(animated: Bool, updateReservation: Bool = true) {
        guard screens.count >= 2,
              let anchor = viewModel.currentAnchor,
              let screen = screens.first(where: { $0.displayUUID == anchor.displayUUID })
        else {
            return
        }
        applyLayout(anchor: anchor, screen: screen, animated: animated, updateReservation: updateReservation)
    }

    private func applyLayout(
        anchor: DockAnchor,
        screen: ScreenDescriptor,
        animated: Bool,
        updateReservation: Bool = true
    ) {
        let metrics = computeMetrics(for: screen, edge: anchor.edge)
        let frame = MagneticSnapEngine.dockFrame(for: screen, edge: anchor.edge, size: metrics.contentSize)

        viewModel.edge = anchor.edge
        viewModel.metrics = metrics
        viewModel.currentAnchor = anchor
        viewModel.isActive = true

        let monitorLabel = screen.isBuiltin ? "내장" : "외장"
        viewModel.statusText = "모니터 \(screens.count)대 연결됨 · \(monitorLabel) \(anchor.edge.displayNameKorean)"

        if let dockPanel {
            dockPanel.currentEdge = anchor.edge
            dockPanel.updateCornerRadius(for: frame.size)
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.2
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    dockPanel.animator().setFrame(frame, display: true)
                }
            } else {
                dockPanel.setFrame(frame, display: true)
            }
        }

        if updateReservation {
            updateWindowReservation(anchor: anchor, screen: screen, metrics: metrics)
        }
    }

    private func updateWindowReservation(
        anchor: DockAnchor,
        screen: ScreenDescriptor,
        metrics: DockLayoutMetrics
    ) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        windowReservationManager.updateReservation(
            screen: screen,
            edge: anchor.edge,
            reservedThickness: metrics.reservedThickness(margin: 6),
            primaryScreenHeight: primaryHeight
        )
    }

    private func computeMetrics(for screen: ScreenDescriptor, edge: DockEdge) -> DockLayoutMetrics {
        let availableLength = (edge.isHorizontal ? screen.visibleFrame.width : screen.visibleFrame.height) - 24
        return DockLayoutMetrics.compute(
            edge: edge,
            availableLength: availableLength,
            itemCount: viewModel.snapshot.totalItemCount,
            dividerCount: viewModel.snapshot.dividerCount,
            preferredIconSize: viewModel.customIconSize
        )
    }

    private func handleDragStart() {
        isResizingEdge = false
        isHoveringResizeEdge = false
        tooltipPanel.hide()
        screens = Self.collectScreenDescriptors()
        forbiddenAnchor = NativeDockDetector.detect(screens: screens, dockPlistURL: syncService.plistURL)
        viewModel.forbiddenAnchor = forbiddenAnchor
        viewModel.isDragging = true
        dockPanel?.alphaValue = 0.88
    }

    private func handleDragMove(cursor: CGPoint) {
        guard let snap = MagneticSnapEngine.nearestValidSnap(
            cursor: cursor,
            screens: screens,
            forbidden: forbiddenAnchor
        ) else {
            previewOverlay.hide()
            return
        }

        let previewMetrics = computeMetrics(for: snap.screen, edge: snap.anchor.edge)
        let previewFrame = MagneticSnapEngine.dockFrame(
            for: snap.screen,
            edge: snap.anchor.edge,
            size: previewMetrics.contentSize
        )
        previewOverlay.show(frame: previewFrame, isForbiddenWarning: snap.isHoveringForbiddenEdge)
    }

    private func handleDragEnd(cursor: CGPoint) {
        previewOverlay.hide()
        dockPanel?.alphaValue = 1.0
        viewModel.isDragging = false

        guard let snap = MagneticSnapEngine.nearestValidSnap(
            cursor: cursor,
            screens: screens,
            forbidden: forbiddenAnchor
        ) else {
            recalculateDockedFrame(animated: true)
            return
        }

        saveAnchor(snap.anchor)
        applyLayout(anchor: snap.anchor, screen: snap.screen, animated: true)
    }

    private func handleHover(item: DockItem?, screenRect: CGRect?) {
        guard !viewModel.isDragging, !isResizingEdge, !isHoveringResizeEdge, let item, let screenRect else {
            if !isHoveringResizeEdge && !isResizingEdge {
                tooltipPanel.hide()
            }
            return
        }
        let currentScreenVF = viewModel.currentAnchor.flatMap { anchor in
            screens.first(where: { $0.displayUUID == anchor.displayUUID })?.visibleFrame
        }
        tooltipPanel.show(
            text: item.name,
            anchorRectInScreen: screenRect,
            dockEdge: viewModel.edge,
            screenVisibleFrame: currentScreenVF
        )
    }

    private func loadSavedAnchor() -> DockAnchor? {
        guard let data = defaults.data(forKey: Self.savedAnchorKey) else { return nil }
        return try? JSONDecoder().decode(DockAnchor.self, from: data)
    }

    private func saveAnchor(_ anchor: DockAnchor) {
        if let data = try? JSONEncoder().encode(anchor) {
            defaults.set(data, forKey: Self.savedAnchorKey)
        }
    }

    private static func collectScreenDescriptors() -> [ScreenDescriptor] {
        NSScreen.screens.enumerated().map { index, screen in
            let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0
            let uuidString: String
            if displayID != 0,
               let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
               let str = CFUUIDCreateString(nil, uuid) as String? {
                uuidString = str
            } else {
                uuidString = "screen-\(index)-\(Int(screen.frame.width))x\(Int(screen.frame.height))"
            }

            return ScreenDescriptor(
                displayUUID: uuidString,
                localizedName: screen.localizedName,
                isBuiltin: displayID != 0 ? CGDisplayIsBuiltin(displayID) != 0 : false,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame
            )
        }
    }
}

@MainActor
enum DockActionHandler {
    static func open(_ item: DockItem) {
        if item.kind == .trash {
            NSWorkspace.shared.open(item.url)
            return
        }
        if item.isWebURL {
            NSWorkspace.shared.open(item.url)
            return
        }

        if let bundleID = item.bundleIdentifier,
           let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            if running.isHidden {
                running.unhide()
            }
            running.activate(options: [])
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: item.url, configuration: config, completionHandler: nil)
            return
        }

        if item.url.pathExtension == "app" {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: item.url, configuration: config, completionHandler: nil)
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    static func quit(_ item: DockItem, force: Bool) {
        guard let bundleID = item.bundleIdentifier else { return }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            if force {
                app.forceTerminate()
            } else {
                app.terminate()
            }
        }
    }

    static func revealInFinder(_ item: DockItem) {
        guard !item.isWebURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    static func emptyTrash() {
        let scriptSource = """
        tell application "Finder"
            if (count of items in trash) > 0 then
                empty trash
            end if
        end tell
        """
        DispatchQueue.global(qos: .userInitiated).async {
            var errorInfo: NSDictionary?
            let script = NSAppleScript(source: scriptSource)
            script?.executeAndReturnError(&errorInfo)
        }
    }
}
