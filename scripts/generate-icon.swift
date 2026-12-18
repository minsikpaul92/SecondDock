#!/usr/bin/env swift
import AppKit
import Foundation

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootDir = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let resourcesDir = rootDir.appendingPathComponent("Resources")
let iconsetDir = rootDir.appendingPathComponent("build/AppIcon.iconset")
let outputIcns = resourcesDir.appendingPathComponent("AppIcon.icns")

try? FileManager.default.removeItem(at: iconsetDir)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: resourcesDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> NSBitmapImageRep? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }

    let size = CGFloat(pixelSize)
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // Standard macOS icon squircle inset (~82% of canvas)
    let inset = size * 0.09
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = rect.width * 0.225
    let squirclePath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Soft drop shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -size * 0.025), blur: size * 0.045, color: NSColor.black.withAlphaComponent(0.32).cgColor)
    cg.addPath(squirclePath)
    cg.setFillColor(NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.24, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Background rich indigo-slate gradient clipped to squircle
    cg.saveGState()
    cg.addPath(squirclePath)
    cg.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.22, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.16, green: 0.22, blue: 0.42, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.22, green: 0.36, blue: 0.66, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        cg.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }

    // Subtle radial glow behind Dock
    let glowColors = [
        NSColor(calibratedRed: 0.38, green: 0.72, blue: 1.0, alpha: 0.35).cgColor,
        NSColor(calibratedRed: 0.38, green: 0.72, blue: 1.0, alpha: 0.0).cgColor
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.28),
            startRadius: 0,
            endCenter: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.28),
            endRadius: rect.width * 0.55,
            options: []
        )
    }

    // Subtle dual-monitor visual cue at top-center
    let screen1 = CGRect(
        x: rect.minX + rect.width * 0.17,
        y: rect.minY + rect.height * 0.48,
        width: rect.width * 0.34,
        height: rect.height * 0.25
    )
    let screen2 = CGRect(
        x: rect.minX + rect.width * 0.49,
        y: rect.minY + rect.height * 0.43,
        width: rect.width * 0.34,
        height: rect.height * 0.25
    )
    for (idx, scr) in [screen1, screen2].enumerated() {
        let scrPath = CGPath(roundedRect: scr, cornerWidth: rect.width * 0.035, cornerHeight: rect.width * 0.035, transform: nil)
        cg.addPath(scrPath)
        cg.setFillColor(NSColor.white.withAlphaComponent(idx == 1 ? 0.18 : 0.10).cgColor)
        cg.fillPath()
        cg.addPath(scrPath)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(idx == 1 ? 0.45 : 0.26).cgColor)
        cg.setLineWidth(max(1.0, size * 0.012))
        cg.strokePath()
    }

    // Frosted floating SecondDock pill in the lower portion
    let dockRect = CGRect(
        x: rect.minX + rect.width * 0.11,
        y: rect.minY + rect.height * 0.16,
        width: rect.width * 0.78,
        height: rect.height * 0.21
    )
    let dockPath = CGPath(roundedRect: dockRect, cornerWidth: dockRect.height * 0.34, cornerHeight: dockRect.height * 0.34, transform: nil)
    cg.addPath(dockPath)
    cg.setFillColor(NSColor.white.withAlphaComponent(0.24).cgColor)
    cg.fillPath()
    cg.addPath(dockPath)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
    cg.setLineWidth(max(1.0, size * 0.012))
    cg.strokePath()

    // 5 colorful mini app icons inside the Dock pill
    let tileColors: [NSColor] = [
        NSColor(calibratedRed: 0.22, green: 0.66, blue: 0.99, alpha: 1.0),
        NSColor(calibratedRed: 0.30, green: 0.85, blue: 0.52, alpha: 1.0),
        NSColor(calibratedRed: 0.99, green: 0.74, blue: 0.22, alpha: 1.0),
        NSColor(calibratedRed: 0.96, green: 0.36, blue: 0.46, alpha: 1.0),
        NSColor(calibratedRed: 0.84, green: 0.87, blue: 0.93, alpha: 1.0)
    ]
    let tileSize = dockRect.height * 0.56
    let gap = (dockRect.width - tileSize * CGFloat(tileColors.count)) / CGFloat(tileColors.count + 1)
    let tileY = dockRect.midY - tileSize * 0.46
    for (i, color) in tileColors.enumerated() {
        let tileX = dockRect.minX + gap + CGFloat(i) * (tileSize + gap)
        let tileRect = CGRect(x: tileX, y: tileY, width: tileSize, height: tileSize)
        let tilePath = CGPath(roundedRect: tileRect, cornerWidth: tileSize * 0.24, cornerHeight: tileSize * 0.24, transform: nil)
        cg.addPath(tilePath)
        cg.setFillColor(color.cgColor)
        cg.fillPath()

        if i == 0 || i == 2 {
            let dotR = max(1.0, tileSize * 0.09)
            let dotRect = CGRect(
                x: tileRect.midX - dotR,
                y: dockRect.minY + dockRect.height * 0.09,
                width: dotR * 2,
                height: dotR * 2
            )
            cg.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
            cg.fillEllipse(in: dotRect)
        }
    }

    // Inner subtle highlight border around squircle
    cg.addPath(squirclePath)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
    cg.setLineWidth(max(1.0, size * 0.015))
    cg.strokePath()

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in entries {
    guard let rep = renderIcon(pixelSize: px),
          let png = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: iconsetDir.appendingPathComponent(filename))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir.path, "-o", outputIcns.path]
try proc.run()
proc.waitUntilExit()

guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}

try? FileManager.default.removeItem(at: iconsetDir)
print("Generated \(outputIcns.path)")
