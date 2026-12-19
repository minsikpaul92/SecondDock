import CoreGraphics
import Foundation

public struct SnapResult: Equatable, Sendable {
    public let anchor: DockAnchor
    public let screen: ScreenDescriptor
    public let isHoveringForbiddenEdge: Bool
    public let forbiddenAnchor: DockAnchor?

    public init(
        anchor: DockAnchor,
        screen: ScreenDescriptor,
        isHoveringForbiddenEdge: Bool,
        forbiddenAnchor: DockAnchor?
    ) {
        self.anchor = anchor
        self.screen = screen
        self.isHoveringForbiddenEdge = isHoveringForbiddenEdge
        self.forbiddenAnchor = forbiddenAnchor
    }
}

public enum MagneticSnapEngine {
    public static let forbiddenHoverThreshold: CGFloat = 80

    public static func isAllowed(_ anchor: DockAnchor, forbidden: DockAnchor?) -> Bool {
        guard let forbidden else { return true }
        return anchor != forbidden
    }

    /// Finds the nearest allowed magnetic snap edge on the monitor under (or nearest to) the cursor.
    public static func nearestValidSnap(
        cursor: CGPoint,
        screens: [ScreenDescriptor],
        forbidden: DockAnchor?
    ) -> SnapResult? {
        guard screens.count >= 2 else { return nil }
        guard let targetScreen = screen(for: cursor, in: screens) else { return nil }

        let distances = edgeDistances(cursor: cursor, in: targetScreen.frame)
        let overallClosest = distances.min(by: { $0.value < $1.value })

        var hoveringForbidden = false
        if let overallClosest, let forbidden {
            let candidate = DockAnchor(displayUUID: targetScreen.displayUUID, edge: overallClosest.key)
            if candidate == forbidden && overallClosest.value <= forbiddenHoverThreshold {
                hoveringForbidden = true
            }
        }

        let allowedEdges = DockEdge.allCases.filter { edge in
            isAllowed(DockAnchor(displayUUID: targetScreen.displayUUID, edge: edge), forbidden: forbidden)
        }
        guard let bestEdge = allowedEdges.min(by: { (distances[$0] ?? .greatestFiniteMagnitude) < (distances[$1] ?? .greatestFiniteMagnitude) }) else {
            return nil
        }

        return SnapResult(
            anchor: DockAnchor(displayUUID: targetScreen.displayUUID, edge: bestEdge),
            screen: targetScreen,
            isHoveringForbiddenEdge: hoveringForbidden,
            forbiddenAnchor: forbidden
        )
    }

    /// Resolves a valid anchor on startup or screen change, avoiding single-monitor mode and native Dock collisions.
    public static func resolveValidAnchor(
        preferred: DockAnchor?,
        screens: [ScreenDescriptor],
        forbidden: DockAnchor?
    ) -> (DockAnchor, ScreenDescriptor)? {
        resolveValidAnchor(
            preference: preferred.map { SavedDockPreference(anchor: $0) },
            screens: screens,
            forbidden: forbidden
        )
    }

    /// Resolves a valid anchor from a saved preference using UUID, hardware ID, name, and built-in fallbacks.
    public static func resolveValidAnchor(
        preference: SavedDockPreference?,
        screens: [ScreenDescriptor],
        forbidden: DockAnchor?
    ) -> (DockAnchor, ScreenDescriptor)? {
        guard screens.count >= 2 else { return nil }

        if let preference,
           let matched = matchScreen(for: preference, in: screens) {
            let candidate = DockAnchor(displayUUID: matched.displayUUID, edge: preference.edge)
            if isAllowed(candidate, forbidden: forbidden) {
                return (candidate, matched)
            }
        }

        // Prefer external monitors first, then built-in
        let orderedScreens = screens.sorted { lhs, rhs in
            if lhs.isBuiltin != rhs.isBuiltin {
                return !lhs.isBuiltin
            }
            return lhs.displayUUID < rhs.displayUUID
        }
        let edgePriority: [DockEdge] = [.bottom, .right, .left, .top]

        for screen in orderedScreens {
            for edge in edgePriority {
                let candidate = DockAnchor(displayUUID: screen.displayUUID, edge: edge)
                if isAllowed(candidate, forbidden: forbidden) {
                    return (candidate, screen)
                }
            }
        }
        return nil
    }

    private static func matchScreen(
        for preference: SavedDockPreference,
        in screens: [ScreenDescriptor]
    ) -> ScreenDescriptor? {
        if let byUUID = screens.first(where: { $0.displayUUID == preference.displayUUID }) {
            return byUUID
        }
        if let hardwareID = preference.hardwareID,
           let byHardwareID = screens.first(where: { $0.hardwareID == hardwareID }) {
            return byHardwareID
        }
        if let name = preference.localizedName,
           let isBuiltin = preference.isBuiltin,
           let byNameAndKind = screens.first(where: { $0.isBuiltin == isBuiltin && $0.localizedName == name }) {
            return byNameAndKind
        }
        if let isBuiltin = preference.isBuiltin {
            let matches = screens.filter { $0.isBuiltin == isBuiltin }
            if matches.count == 1 {
                return matches[0]
            }
        }
        return nil
    }

    /// Computes the docked panel frame inside `screen.visibleFrame` so menu bar and notch are never overlapped.
    public static func dockFrame(
        for screen: ScreenDescriptor,
        edge: DockEdge,
        size: CGSize,
        margin: CGFloat = 6
    ) -> CGRect {
        let vf = screen.visibleFrame
        var x: CGFloat
        var y: CGFloat

        switch edge {
        case .bottom:
            x = vf.midX - (size.width / 2)
            y = vf.minY + margin
        case .top:
            x = vf.midX - (size.width / 2)
            y = vf.maxY - size.height - margin
        case .left:
            x = vf.minX + margin
            y = vf.midY - (size.height / 2)
        case .right:
            x = vf.maxX - size.width - margin
            y = vf.midY - (size.height / 2)
        }

        let minX = vf.minX + margin
        let maxX = max(minX, vf.maxX - size.width - margin)
        let minY = vf.minY + margin
        let maxY = max(minY, vf.maxY - size.height - margin)

        x = min(max(x, minX), maxX)
        y = min(max(y, minY), maxY)

        return CGRect(x: round(x), y: round(y), width: size.width, height: size.height)
    }

    /// Converts top-left Quartz CGWindow bounds to bottom-left AppKit global coordinates.
    public static func cgRectToAppKit(_ cgRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: cgRect.origin.x,
            y: primaryScreenHeight - cgRect.origin.y - cgRect.size.height,
            width: cgRect.size.width,
            height: cgRect.size.height
        )
    }

    /// Converts bottom-left AppKit global coordinates to top-left Quartz CG coordinates.
    public static func appKitRectToCG(_ appKitRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: appKitRect.origin.x,
            y: primaryScreenHeight - appKitRect.origin.y - appKitRect.size.height,
            width: appKitRect.size.width,
            height: appKitRect.size.height
        )
    }

    private static func screen(for point: CGPoint, in screens: [ScreenDescriptor]) -> ScreenDescriptor? {
        if let direct = screens.first(where: { $0.frame.contains(point) }) {
            return direct
        }
        return screens.min { lhs, rhs in
            squaredDistance(from: point, to: lhs.frame) < squaredDistance(from: point, to: rhs.frame)
        }
    }

    private static func squaredDistance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx: CGFloat
        if point.x < rect.minX {
            dx = rect.minX - point.x
        } else if point.x > rect.maxX {
            dx = point.x - rect.maxX
        } else {
            dx = 0
        }

        let dy: CGFloat
        if point.y < rect.minY {
            dy = rect.minY - point.y
        } else if point.y > rect.maxY {
            dy = point.y - rect.maxY
        } else {
            dy = 0
        }
        return dx * dx + dy * dy
    }

    private static func edgeDistances(cursor: CGPoint, in frame: CGRect) -> [DockEdge: CGFloat] {
        [
            .bottom: abs(cursor.y - frame.minY),
            .top: abs(frame.maxY - cursor.y),
            .left: abs(cursor.x - frame.minX),
            .right: abs(frame.maxX - cursor.x)
        ]
    }
}
