import AppKit
import XCTest
@testable import SecondDockCore

@MainActor
final class MemoryLifecycleTests: XCTestCase {
    func testIconCacheDeallocatesWithoutRetainCycles() {
        weak var weakCache: IconCache?
        autoreleasepool {
            let cache = IconCache(countLimit: 32, totalCostLimitBytes: 4 * 1024 * 1024)
            weakCache = cache
            let item = DockItem(
                id: "system.trash",
                name: "휴지통",
                url: URL(fileURLWithPath: "/tmp"),
                bundleIdentifier: nil,
                kind: .trash
            )
            _ = cache.icon(for: item)
            cache.clear()
        }
        XCTAssertNil(weakCache, "IconCache should deallocate cleanly with zero retain cycles")
    }

    func testIconDownscaleBoundsPixelDimensions() {
        let largeImage = NSImage(size: NSSize(width: 512, height: 512))
        largeImage.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 512, height: 512).fill()
        largeImage.unlockFocus()

        let downscaled = IconCache.downscale(largeImage, pixelDimension: 128)
        let rep = downscaled.representations.first
        XCTAssertNotNil(rep)
        XCTAssertLessThanOrEqual(rep?.pixelsWide ?? 0, 128)
        XCTAssertLessThanOrEqual(rep?.pixelsHigh ?? 0, 128)
    }
}
