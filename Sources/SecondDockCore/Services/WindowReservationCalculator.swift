import CoreGraphics
import Foundation

public enum WindowReservationCalculator {
    /// Returns a clamped window frame in Quartz CG (top-left origin) coordinates if the window
    /// resides on SecondDock's screen and overlaps the reserved Dock strip; returns `nil` if no change is needed.
    public static func clampedWindowFrame(
        windowFrameCG: CGRect,
        screenFrameCG: CGRect,
        visibleFrameCG: CGRect,
        edge: DockEdge,
        reservedThickness: CGFloat
    ) -> CGRect? {
        guard reservedThickness > 0 else { return nil }
        guard windowFrameCG.width >= 100, windowFrameCG.height >= 80 else { return nil }

        // Skip native fullscreen windows (covering full screen height including menu bar)
        if windowFrameCG.width >= screenFrameCG.width - 1,
           windowFrameCG.height >= screenFrameCG.height - 1,
           screenFrameCG.height - visibleFrameCG.height > 10 {
            return nil
        }

        // Only adjust windows primarily located on the Dock's target screen
        let intersection = windowFrameCG.intersection(screenFrameCG)
        guard !intersection.isNull, !intersection.isEmpty else { return nil }
        let windowArea = windowFrameCG.width * windowFrameCG.height
        let overlapRatio = (intersection.width * intersection.height) / max(1, windowArea)
        let center = CGPoint(x: windowFrameCG.midX, y: windowFrameCG.midY)
        guard overlapRatio >= 0.5 || screenFrameCG.contains(center) else { return nil }

        var newFrame = windowFrameCG
        let tolerance: CGFloat = 1.0

        switch edge {
        case .bottom:
            let allowedMaxY = visibleFrameCG.maxY - reservedThickness
            guard windowFrameCG.maxY > allowedMaxY + tolerance else { return nil }

            let minHeight: CGFloat = 180
            let clampedTop = max(windowFrameCG.minY, visibleFrameCG.minY)
            let availableBelowTop = allowedMaxY - clampedTop
            if availableBelowTop >= minHeight {
                newFrame.origin.y = clampedTop
                newFrame.size.height = round(availableBelowTop)
            } else {
                // Small floating window near bottom: nudge upward instead of crushing height
                let shiftedY = max(visibleFrameCG.minY, allowedMaxY - windowFrameCG.height)
                newFrame.origin.y = round(shiftedY)
                newFrame.size.height = round(min(windowFrameCG.height, allowedMaxY - shiftedY))
            }

        case .top:
            let allowedMinY = visibleFrameCG.minY + reservedThickness
            guard windowFrameCG.minY < allowedMinY - tolerance else { return nil }

            let overlap = allowedMinY - windowFrameCG.minY
            newFrame.origin.y = round(allowedMinY)
            let candidateHeight = windowFrameCG.height - overlap
            let maxPossibleHeight = max(120, visibleFrameCG.maxY - allowedMinY)
            if candidateHeight >= 180 {
                newFrame.size.height = round(min(candidateHeight, maxPossibleHeight))
            } else {
                newFrame.size.height = round(min(windowFrameCG.height, maxPossibleHeight))
            }

        case .left:
            let allowedMinX = visibleFrameCG.minX + reservedThickness
            guard windowFrameCG.minX < allowedMinX - tolerance else { return nil }

            let overlap = allowedMinX - windowFrameCG.minX
            newFrame.origin.x = round(allowedMinX)
            let candidateWidth = windowFrameCG.width - overlap
            let maxPossibleWidth = max(200, visibleFrameCG.maxX - allowedMinX)
            if candidateWidth >= 220 {
                newFrame.size.width = round(min(candidateWidth, maxPossibleWidth))
            } else {
                newFrame.size.width = round(min(windowFrameCG.width, maxPossibleWidth))
            }

        case .right:
            let allowedMaxX = visibleFrameCG.maxX - reservedThickness
            guard windowFrameCG.maxX > allowedMaxX + tolerance else { return nil }

            let minWidth: CGFloat = 220
            let clampedLeft = max(windowFrameCG.minX, visibleFrameCG.minX)
            let availableRightOfLeft = allowedMaxX - clampedLeft
            if availableRightOfLeft >= minWidth {
                newFrame.origin.x = clampedLeft
                newFrame.size.width = round(availableRightOfLeft)
            } else {
                let shiftedX = max(visibleFrameCG.minX, allowedMaxX - windowFrameCG.width)
                newFrame.origin.x = round(shiftedX)
                newFrame.size.width = round(min(windowFrameCG.width, allowedMaxX - shiftedX))
            }
        }

        let changed = abs(newFrame.origin.x - windowFrameCG.origin.x) >= tolerance
            || abs(newFrame.origin.y - windowFrameCG.origin.y) >= tolerance
            || abs(newFrame.size.width - windowFrameCG.size.width) >= tolerance
            || abs(newFrame.size.height - windowFrameCG.size.height) >= tolerance

        return changed ? newFrame : nil
    }
}
