import CoreGraphics
import Foundation

public struct DisplaySpaceInfo: Equatable, Sendable {
    public let displayIdentifier: String
    public let currentSpaceType: Int

    public init(displayIdentifier: String, currentSpaceType: Int) {
        self.displayIdentifier = displayIdentifier
        self.currentSpaceType = currentSpaceType
    }
}

public struct WindowOverlayInfo: Equatable, Sendable {
    public let ownerName: String
    public let ownerPID: Int32
    public let layer: Int
    public let alpha: Double
    public let boundsCG: CGRect

    public init(
        ownerName: String,
        ownerPID: Int32,
        layer: Int,
        alpha: Double,
        boundsCG: CGRect
    ) {
        self.ownerName = ownerName
        self.ownerPID = ownerPID
        self.layer = layer
        self.alpha = alpha
        self.boundsCG = boundsCG
    }
}

public enum FullscreenDetector {
    /// macOS managed space type for native fullscreen spaces.
    public static let nativeFullscreenSpaceType = 4

    public static let ignoredSystemOwners: Set<String> = [
        "Dock",
        "Window Server",
        "Wallpaper",
        "Control Center",
        "Notification Center",
        "SystemUIServer",
        "Spotlight",
        "SecondDock",
        "SecondDockApp"
    ]

    /// Returns `true` if the target display's active Space is a native macOS fullscreen Space.
    public static func isNativeFullscreenSpace(
        targetDisplayUUID: String,
        displaySpaces: [DisplaySpaceInfo]
    ) -> Bool {
        if let matched = displaySpaces.first(where: { $0.displayIdentifier == targetDisplayUUID }) {
            return matched.currentSpaceType == nativeFullscreenSpaceType
        }
        if displaySpaces.count == 1 && displaySpaces[0].displayIdentifier == "Main" {
            return displaySpaces[0].currentSpaceType == nativeFullscreenSpaceType
        }
        return false
    }

    /// Returns `true` if a non-system on-screen window covers the entire target screen frame
    /// (including menu bar area), such as borderless video or game fullscreen.
    public static func hasFullscreenWindowCovering(
        screenFrameCG: CGRect,
        windows: [WindowOverlayInfo],
        ignoringPID: Int32,
        tolerance: CGFloat = 2.0
    ) -> Bool {
        guard screenFrameCG.width > 0, screenFrameCG.height > 0 else { return false }

        for window in windows {
            if window.ownerPID == ignoringPID { continue }
            if window.alpha <= 0.01 { continue }
            if ignoredSystemOwners.contains(window.ownerName) { continue }
            if window.layer < 0 || window.layer == 20 || window.layer == 24 || window.layer == 25 { continue }

            let b = window.boundsCG
            if b.minX <= screenFrameCG.minX + tolerance
                && b.minY <= screenFrameCG.minY + tolerance
                && b.maxX >= screenFrameCG.maxX - tolerance
                && b.maxY >= screenFrameCG.maxY - tolerance {
                return true
            }
        }

        return false
    }
}
