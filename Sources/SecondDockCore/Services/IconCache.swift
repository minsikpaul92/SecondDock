import AppKit
import Foundation

@MainActor
public final class IconCache {
    private let cache = NSCache<NSString, NSImage>()
    public let maxPixelDimension: Int

    public init(countLimit: Int = 128, totalCostLimitBytes: Int = 16 * 1024 * 1024, maxPixelDimension: Int = 128) {
        self.maxPixelDimension = maxPixelDimension
        cache.countLimit = countLimit
        cache.totalCostLimit = totalCostLimitBytes
    }

    public func icon(for item: DockItem) -> NSImage {
        let key = item.id as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let resized: NSImage = autoreleasepool {
            let source = loadSourceImage(for: item)
            return Self.downscale(source, pixelDimension: maxPixelDimension)
        }
        let cost = maxPixelDimension * maxPixelDimension * 4
        cache.setObject(resized, forKey: key, cost: cost)
        return resized
    }

    public func clear() {
        cache.removeAllObjects()
    }

    public func invalidate(id: String) {
        cache.removeObject(forKey: id as NSString)
    }

    private func loadSourceImage(for item: DockItem) -> NSImage {
        if item.kind == .trash {
            return loadTrashIcon(trashURL: item.url)
        }
        if item.isWebURL {
            if let safariURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
                return NSWorkspace.shared.icon(forFile: safariURL.path)
            }
            return NSImage(systemSymbolName: "globe", accessibilityDescription: item.name) ?? NSImage()
        }
        return NSWorkspace.shared.icon(forFile: item.url.path)
    }

    private func loadTrashIcon(trashURL: URL) -> NSImage {
        // Check emptiness only if readable without triggering permission prompts
        if let contents = try? FileManager.default.contentsOfDirectory(atPath: trashURL.path) {
            let name = contents.isEmpty ? NSImage.trashEmptyName : NSImage.trashFullName
            if let img = NSImage(named: name) {
                return img
            }
        }
        // Always prefer macOS built-in Trash icon over NSWorkspace.icon(forFile:) which renders a folder
        if let emptyImg = NSImage(named: NSImage.trashEmptyName) {
            return emptyImg
        }
        if let fullImg = NSImage(named: NSImage.trashFullName) {
            return fullImg
        }
        return NSImage()
    }

    /// Downscales multi-representation NSWorkspace icons (often up to 1024px) into a single compact bitmap.
    public static func downscale(_ image: NSImage, pixelDimension: Int = 128) -> NSImage {
        let dim = max(16, pixelDimension)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: dim,
            pixelsHigh: dim,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return image
        }

        let targetSize = NSSize(width: dim, height: dim)
        rep.size = targetSize

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            image.draw(
                in: NSRect(origin: .zero, size: targetSize),
                from: .zero,
                operation: .copy,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        let result = NSImage(size: NSSize(width: 64, height: 64))
        result.addRepresentation(rep)
        return result
    }
}
