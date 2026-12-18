import AppKit
import CoreGraphics
import Foundation
import SecondDockCore

@MainActor
enum NativeDockDetector {
    /// Detects the `(displayUUID, edge)` currently occupied by the native macOS Dock.
    static func detect(screens: [ScreenDescriptor], dockPlistURL: URL) -> DockAnchor? {
        guard !screens.isEmpty else { return nil }

        let plistData = try? Data(contentsOf: dockPlistURL)
        let edge = plistData.map(DockPlistParser.parseOrientation) ?? .bottom

        // Method A: visibleFrame inset (accurate whenever Dock auto-hide is OFF)
        for screen in screens {
            let inset: CGFloat
            switch edge {
            case .bottom:
                inset = screen.visibleFrame.minY - screen.frame.minY
            case .left:
                inset = screen.visibleFrame.minX - screen.frame.minX
            case .right:
                inset = screen.frame.maxX - screen.visibleFrame.maxX
            case .top:
                inset = screen.frame.maxY - screen.visibleFrame.maxY
            }
            if inset > 4.0 {
                return DockAnchor(displayUUID: screen.displayUUID, edge: edge)
            }
        }

        // Method B: CGWindowListCopyWindowInfo fallback (handles Dock auto-hide ON)
        if let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
           let primaryHeight = NSScreen.screens.first?.frame.height {
            var bestMatch: (ScreenDescriptor, CGFloat)?
            for win in windowList {
                guard (win[kCGWindowOwnerName as String] as? String) == "Dock",
                      let layer = win[kCGWindowLayer as String] as? Int,
                      layer == 20,
                      let boundsDict = win[kCGWindowBounds as String] as? NSDictionary,
                      let cgRect = CGRect(dictionaryRepresentation: boundsDict)
                else {
                    continue
                }
                let appKitRect = MagneticSnapEngine.cgRectToAppKit(cgRect, primaryScreenHeight: primaryHeight)
                for screen in screens {
                    let area = intersectionArea(appKitRect, screen.frame)
                    if area > 0 && (bestMatch == nil || area > bestMatch!.1) {
                        bestMatch = (screen, area)
                    }
                }
            }
            if let matched = bestMatch?.0 {
                return DockAnchor(displayUUID: matched.displayUUID, edge: edge)
            }
        }

        // Method C: deterministic orientation fallback
        switch edge {
        case .left:
            if let leftmost = screens.min(by: { $0.frame.minX < $1.frame.minX }) {
                return DockAnchor(displayUUID: leftmost.displayUUID, edge: .left)
            }
        case .right:
            if let rightmost = screens.max(by: { $0.frame.maxX < $1.frame.maxX }) {
                return DockAnchor(displayUUID: rightmost.displayUUID, edge: .right)
            }
        case .bottom, .top:
            if let primary = screens.first {
                return DockAnchor(displayUUID: primary.displayUUID, edge: edge)
            }
        }
        return nil
    }

    private static func intersectionArea(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let inter = a.intersection(b)
        guard !inter.isNull && !inter.isEmpty else { return 0 }
        return inter.width * inter.height
    }
}
