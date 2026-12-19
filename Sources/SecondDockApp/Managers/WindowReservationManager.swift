import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import OSLog
import SecondDockCore

private let log = Logger(subsystem: "com.seconddock.app", category: "reservation")

@MainActor
final class WindowReservationManager {
    private static let enabledDefaultsKey = "seconddock.reserveWindowArea"
    private static let appNotifications = [
        kAXWindowResizedNotification,
        kAXWindowMovedNotification,
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXWindowCreatedNotification
    ]
    private static let windowNotifications = [
        kAXWindowResizedNotification,
        kAXWindowMovedNotification
    ]

    private(set) var isEnabled: Bool
    var hasAccessibilityPermission: Bool { AXIsProcessTrusted() }
    var onStatusChanged: (() -> Void)?

    private var targetScreen: ScreenDescriptor?
    private var targetEdge: DockEdge = .bottom
    private var reservedThickness: CGFloat = 0
    private var primaryScreenHeight: CGFloat = 0

    private var isWorkspaceObserving = false
    private var wasTrusted = AXIsProcessTrusted()
    private var isAdjusting = false
    private var workspaceToken: NSObjectProtocol?

    private var axObserver: AXObserver?
    private var axObservedApp: AXUIElement?
    private var axObservedWindow: AXUIElement?
    private var axRunLoopSource: CFRunLoopSource?
    private var observedPID: pid_t = 0

    private var fastClampWorkItem: DispatchWorkItem?
    private var settleClampWorkItem: DispatchWorkItem?

    init() {
        if UserDefaults.standard.object(forKey: Self.enabledDefaultsKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledDefaultsKey)
        }
        log.notice("launch: AXIsProcessTrusted=\(AXIsProcessTrusted(), privacy: .public) enabled=\(self.isEnabled, privacy: .public) path=\(Bundle.main.bundlePath, privacy: .public)")
    }

    deinit {
        fastClampWorkItem?.cancel()
        settleClampWorkItem?.cancel()
        if let token = workspaceToken {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        if let source = axRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    func updateReservation(
        screen: ScreenDescriptor?,
        edge: DockEdge,
        reservedThickness: CGFloat,
        primaryScreenHeight: CGFloat
    ) {
        self.targetScreen = screen
        self.targetEdge = edge
        self.reservedThickness = reservedThickness
        self.primaryScreenHeight = primaryScreenHeight

        guard screen != nil, isEnabled else {
            stop()
            return
        }

        // Keep workspace activation observer alive so permission grant takes effect immediately without restart
        startWorkspaceObserverIfNeeded()

        let trusted = AXIsProcessTrusted()
        wasTrusted = trusted
        guard trusted else {
            detachObserver()
            return
        }

        if let frontApp = NSWorkspace.shared.frontmostApplication {
            attachObserverIfNeeded(for: frontApp.processIdentifier)
        }
        clampVisibleStandardWindowsOnTargetScreen()
    }

    func setEnabled(_ enabled: Bool, promptIfNeeded: Bool = true) {
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.enabledDefaultsKey)
        onStatusChanged?()

        if enabled && promptIfNeeded && !AXIsProcessTrusted() {
            requestAccessibilityPermission()
        }

        if enabled, targetScreen != nil {
            startWorkspaceObserverIfNeeded()
            if AXIsProcessTrusted() {
                if let frontApp = NSWorkspace.shared.frontmostApplication {
                    attachObserverIfNeeded(for: frontApp.processIdentifier)
                }
                clampVisibleStandardWindowsOnTargetScreen()
            } else {
                detachObserver()
            }
        } else {
            stop()
        }
    }

    func requestAccessibilityPermission() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if !AXIsProcessTrusted(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        onStatusChanged?()
    }

    func stop() {
        cancelPendingClamps()
        detachObserver()

        if let token = workspaceToken {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            workspaceToken = nil
        }
        isWorkspaceObserving = false
    }

    private func startWorkspaceObserverIfNeeded() {
        guard !isWorkspaceObserving else { return }
        isWorkspaceObserving = true

        workspaceToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            Task { @MainActor [weak self] in
                self?.handleActivatedApplication(pid: pid)
            }
        }
    }

    private func handleActivatedApplication(pid: pid_t?) {
        guard isWorkspaceObserving, isEnabled, targetScreen != nil else { return }

        let trusted = AXIsProcessTrusted()
        if trusted != wasTrusted {
            wasTrusted = trusted
            log.notice("AXIsProcessTrusted changed to \(trusted, privacy: .public)")
            onStatusChanged?()
            if trusted {
                clampVisibleStandardWindowsOnTargetScreen()
            }
        }

        guard trusted else {
            detachObserver()
            return
        }

        if let pid {
            attachObserverIfNeeded(for: pid)
            scheduleTwoStageClamp(element: nil, retryCount: 0)
        }
    }

    private func attachObserverIfNeeded(for pid: pid_t) {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        guard pid > 0, pid != selfPID else {
            detachObserver()
            return
        }
        if observedPID == pid && axObserver != nil {
            refreshFocusedWindowObservation()
            return
        }

        detachObserver()

        var observer: AXObserver?
        let status = AXObserverCreate(pid, windowReservationAXCallback, &observer)
        guard status == .success, let observer else {
            log.error("AXObserverCreate pid=\(pid, privacy: .public) failed: \(status.rawValue, privacy: .public)")
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for notif in Self.appNotifications {
            AXObserverAddNotification(observer, appElement, notif as CFString, refcon)
        }

        let source = AXObserverGetRunLoopSource(observer)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)

        self.axObserver = observer
        self.axObservedApp = appElement
        self.axRunLoopSource = source
        self.observedPID = pid

        refreshFocusedWindowObservation()
    }

    private func refreshFocusedWindowObservation() {
        guard let observer = axObserver, let appElement = axObservedApp else { return }
        let newWindow = focusedWindow(of: appElement)

        if let oldWindow = axObservedWindow {
            if let newWindow, CFEqual(oldWindow, newWindow) {
                return
            }
            for notif in Self.windowNotifications {
                AXObserverRemoveNotification(observer, oldWindow, notif as CFString)
            }
            axObservedWindow = nil
        }

        if let newWindow {
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            for notif in Self.windowNotifications {
                AXObserverAddNotification(observer, newWindow, notif as CFString, refcon)
            }
            axObservedWindow = newWindow
        }
    }

    private func detachObserver() {
        if let source = axRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        if let observer = axObserver {
            if let windowElement = axObservedWindow {
                for notif in Self.windowNotifications {
                    AXObserverRemoveNotification(observer, windowElement, notif as CFString)
                }
            }
            if let appElement = axObservedApp {
                for notif in Self.appNotifications {
                    AXObserverRemoveNotification(observer, appElement, notif as CFString)
                }
            }
        }
        axRunLoopSource = nil
        axObservedWindow = nil
        axObservedApp = nil
        axObserver = nil
        observedPID = 0
    }

    fileprivate func handleAXEvent(element: AXUIElement, notification: String) {
        guard isWorkspaceObserving, !isAdjusting else { return }
        log.debug("AX \(notification, privacy: .public) pid=\(self.observedPID, privacy: .public)")
        if notification == kAXFocusedWindowChangedNotification || notification == kAXMainWindowChangedNotification {
            refreshFocusedWindowObservation()
            scheduleTwoStageClamp(element: nil, retryCount: 0)
            return
        }
        scheduleTwoStageClamp(element: element, retryCount: 0)
    }

    private func cancelPendingClamps() {
        fastClampWorkItem?.cancel()
        fastClampWorkItem = nil
        settleClampWorkItem?.cancel()
        settleClampWorkItem = nil
    }

    private func scheduleTwoStageClamp(element: AXUIElement?, retryCount: Int) {
        guard isWorkspaceObserving, isEnabled, AXIsProcessTrusted() else { return }
        cancelPendingClamps()

        if NSEvent.pressedMouseButtons != 0 {
            let retryItem = DispatchWorkItem { [weak self] in
                guard let self, self.isWorkspaceObserving, self.isEnabled, AXIsProcessTrusted() else { return }
                if NSEvent.pressedMouseButtons != 0 {
                    if retryCount < 15 {
                        self.scheduleTwoStageClamp(element: element, retryCount: retryCount + 1)
                    }
                    return
                }
                self.performClamp(element: element)
            }
            fastClampWorkItem = retryItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: retryItem)
            return
        }

        // Fast pass (30ms) + settle pass (180ms) catches Rectangle multi-pass & Electron tiling
        let fastItem = DispatchWorkItem { [weak self] in
            self?.performClamp(element: element)
        }
        fastClampWorkItem = fastItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: fastItem)

        let settleItem = DispatchWorkItem { [weak self] in
            self?.performClamp(element: element)
        }
        settleClampWorkItem = settleItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: settleItem)
    }

    private func performClamp(element: AXUIElement?) {
        guard isWorkspaceObserving, isEnabled, AXIsProcessTrusted(), NSEvent.pressedMouseButtons == 0 else {
            return
        }
        if let element {
            clampIfStandardWindow(element)
        } else if let appElement = axObservedApp, let focused = focusedWindow(of: appElement) {
            clampIfStandardWindow(focused)
        }
    }

    private func clampVisibleStandardWindowsOnTargetScreen() {
        guard targetScreen != nil, isEnabled, AXIsProcessTrusted() else { return }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        autoreleasepool {
            for app in NSWorkspace.shared.runningApplications {
                guard app.activationPolicy == .regular, app.processIdentifier != selfPID else {
                    continue
                }
                let appElement = AXUIElementCreateApplication(app.processIdentifier)
                if let focused = focusedWindow(of: appElement) {
                    clampIfStandardWindow(focused)
                }
            }
        }
    }

    private func focusedWindow(of appElement: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value)
        guard err == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func clampIfStandardWindow(_ element: AXUIElement) {
        guard !isAdjusting, let targetScreen else { return }

        let windowElement: AXUIElement
        if let role = stringAttribute(element, attribute: kAXRoleAttribute), role == kAXWindowRole {
            windowElement = element
        } else if let parentWindow = elementAttribute(element, attribute: kAXWindowAttribute) {
            windowElement = parentWindow
        } else {
            return
        }

        if let subrole = stringAttribute(windowElement, attribute: kAXSubroleAttribute),
           subrole != kAXStandardWindowSubrole {
            return
        }

        if boolAttribute(windowElement, attribute: "AXFullScreen") == true {
            return
        }

        guard let origin = pointAttribute(windowElement, attribute: kAXPositionAttribute),
              let size = sizeAttribute(windowElement, attribute: kAXSizeAttribute) else {
            return
        }

        let windowFrameCG = CGRect(origin: origin, size: size)
        let screenFrameCG = MagneticSnapEngine.appKitRectToCG(targetScreen.frame, primaryScreenHeight: primaryScreenHeight)
        let visibleFrameCG = MagneticSnapEngine.appKitRectToCG(targetScreen.visibleFrame, primaryScreenHeight: primaryScreenHeight)

        guard let clamped = WindowReservationCalculator.clampedWindowFrame(
            windowFrameCG: windowFrameCG,
            screenFrameCG: screenFrameCG,
            visibleFrameCG: visibleFrameCG,
            edge: targetEdge,
            reservedThickness: reservedThickness
        ) else {
            log.debug("no clamp needed for \(NSStringFromRect(windowFrameCG), privacy: .public)")
            return
        }

        isAdjusting = true
        defer { isAdjusting = false }
        log.notice("clamp \(NSStringFromRect(windowFrameCG), privacy: .public) -> \(NSStringFromRect(clamped), privacy: .public)")

        // Temporarily disable AXEnhancedUserInterface for Electron/Chromium apps (same pattern as Rectangle)
        var pid: pid_t = 0
        var appElementForWindow: AXUIElement?
        var wasEnhancedUI = false
        if AXUIElementGetPid(windowElement, &pid) == .success, pid > 0 {
            let appEl = AXUIElementCreateApplication(pid)
            if boolAttribute(appEl, attribute: "AXEnhancedUserInterface") == true {
                wasEnhancedUI = true
                appElementForWindow = appEl
                AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
            }
        }
        defer {
            if wasEnhancedUI, let appEl = appElementForWindow {
                AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            }
        }

        // Apply size before position when shrinking so macOS doesn't clamp origin against screen bounds
        if abs(clamped.size.width - windowFrameCG.size.width) >= 1.0
            || abs(clamped.size.height - windowFrameCG.size.height) >= 1.0 {
            var newSize = clamped.size
            if let sizeValue = AXValueCreate(.cgSize, &newSize) {
                let err = AXUIElementSetAttributeValue(windowElement, kAXSizeAttribute as CFString, sizeValue)
                log.notice("set size -> AXError \(err.rawValue, privacy: .public)")
            }
        }
        if abs(clamped.origin.x - windowFrameCG.origin.x) >= 1.0
            || abs(clamped.origin.y - windowFrameCG.origin.y) >= 1.0 {
            var newPos = clamped.origin
            if let posValue = AXValueCreate(.cgPoint, &newPos) {
                let err = AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posValue)
                log.notice("set position -> AXError \(err.rawValue, privacy: .public)")
            }
        }
    }

    private func stringAttribute(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success else { return nil }
        return value as? String
    }

    private func boolAttribute(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success else { return nil }
        return (value as? NSNumber)?.boolValue
    }

    private func elementAttribute(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func pointAttribute(_ element: AXUIElement, attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        let axVal = value as! AXValue
        return AXValueGetValue(axVal, .cgPoint, &point) ? point : nil
    }

    private func sizeAttribute(_ element: AXUIElement, attribute: String) -> CGSize? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        let axVal = value as! AXValue
        return AXValueGetValue(axVal, .cgSize, &size) ? size : nil
    }
}

private func windowReservationAXCallback(
    observer: AXObserver,
    element: AXUIElement,
    notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let manager = Unmanaged<WindowReservationManager>.fromOpaque(refcon).takeUnretainedValue()
    let notifName = notification as String
    MainActor.assumeIsolated {
        manager.handleAXEvent(element: element, notification: notifName)
    }
}
