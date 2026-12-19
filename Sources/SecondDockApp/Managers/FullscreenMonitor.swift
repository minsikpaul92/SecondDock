import AppKit
import CoreGraphics
import Foundation
import OSLog
import SecondDockCore

private let log = Logger(subsystem: "com.seconddock.app", category: "fullscreen")

@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> Int32

@_silgen_name("CGSCopyManagedDisplaySpaces")
private func CGSCopyManagedDisplaySpaces(_ cid: Int32) -> Unmanaged<CFArray>?

@MainActor
final class FullscreenMonitor {
    var onFullscreenStateChanged: ((Bool) -> Void)?
    private(set) var isTargetScreenFullscreen: Bool = false

    private var targetScreen: ScreenDescriptor?
    private var primaryScreenHeight: CGFloat = 0
    private var isRunning = false
    private var workspaceTokens: [NSObjectProtocol] = []
    private var pollTimer: Timer?

    deinit {
        pollTimer?.invalidate()
        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens {
            center.removeObserver(token)
        }
    }

    func start(targetScreen: ScreenDescriptor, primaryScreenHeight: CGFloat) {
        self.targetScreen = targetScreen
        self.primaryScreenHeight = primaryScreenHeight

        if !isRunning {
            isRunning = true

            let center = NSWorkspace.shared.notificationCenter
            let names: [NSNotification.Name] = [
                NSWorkspace.activeSpaceDidChangeNotification,
                NSWorkspace.didActivateApplicationNotification
            ]
            for name in names {
                let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.evaluateNow()
                    }
                }
                workspaceTokens.append(token)
            }

            // Lightweight poll catches borderless video/game fullscreen where no Space notification fires
            pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.evaluateNow()
                }
            }
        }

        evaluateNow()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil

        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens {
            center.removeObserver(token)
        }
        workspaceTokens.removeAll()

        isRunning = false
        targetScreen = nil
        isTargetScreenFullscreen = false
    }

    func evaluateNow() {
        guard isRunning, let screen = targetScreen else { return }

        let spaceInfos = readDisplaySpaces()
        let isNativeSpaceFS = FullscreenDetector.isNativeFullscreenSpace(
            targetDisplayUUID: screen.displayUUID,
            displaySpaces: spaceInfos
        )

        let isWindowFS: Bool
        if isNativeSpaceFS {
            isWindowFS = false
        } else {
            let screenFrameCG = MagneticSnapEngine.appKitRectToCG(
                screen.frame,
                primaryScreenHeight: primaryScreenHeight
            )
            let windows = readOnScreenWindows()
            isWindowFS = FullscreenDetector.hasFullscreenWindowCovering(
                screenFrameCG: screenFrameCG,
                windows: windows,
                ignoringPID: ProcessInfo.processInfo.processIdentifier
            )
        }

        let nowFullscreen = isNativeSpaceFS || isWindowFS
        if nowFullscreen != isTargetScreenFullscreen {
            isTargetScreenFullscreen = nowFullscreen
            log.notice("fullscreen changed -> \(nowFullscreen, privacy: .public) (space=\(isNativeSpaceFS, privacy: .public), window=\(isWindowFS, privacy: .public))")
            onFullscreenStateChanged?(nowFullscreen)
        }
    }

    private func readDisplaySpaces() -> [DisplaySpaceInfo] {
        guard let rawArray = CGSCopyManagedDisplaySpaces(CGSMainConnectionID())?.takeRetainedValue() as? [[String: Any]] else {
            return []
        }

        return rawArray.compactMap { entry in
            guard let displayID = entry["Display Identifier"] as? String,
                  let currentSpace = entry["Current Space"] as? [String: Any],
                  let spaceType = currentSpace["type"] as? Int else {
                return nil
            }
            return DisplaySpaceInfo(displayIdentifier: displayID, currentSpaceType: spaceType)
        }
    }

    private func readOnScreenWindows() -> [WindowOverlayInfo] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        return list.compactMap { entry in
            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict) else {
                return nil
            }
            let ownerName = (entry[kCGWindowOwnerName as String] as? String) ?? ""
            let ownerPID = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            return WindowOverlayInfo(
                ownerName: ownerName,
                ownerPID: ownerPID,
                layer: layer,
                alpha: alpha,
                boundsCG: rect
            )
        }
    }
}
