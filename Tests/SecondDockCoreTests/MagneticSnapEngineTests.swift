import CoreGraphics
import XCTest
@testable import SecondDockCore

final class MagneticSnapEngineTests: XCTestCase {
    private let external = ScreenDescriptor(
        displayUUID: "EXT-UUID",
        localizedName: "LG UltraFine",
        isBuiltin: false,
        frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050)
    )

    private let builtin = ScreenDescriptor(
        displayUUID: "BUILTIN-UUID",
        localizedName: "Built-in Retina Display",
        isBuiltin: true,
        frame: CGRect(x: 117, y: -1107, width: 1710, height: 1107),
        visibleFrame: CGRect(x: 117, y: -1052, width: 1710, height: 1018.5)
    )

    func testSingleScreenReturnsNil() {
        XCTAssertNil(MagneticSnapEngine.nearestValidSnap(cursor: CGPoint(x: 500, y: 500), screens: [builtin], forbidden: nil))
        XCTAssertNil(MagneticSnapEngine.resolveValidAnchor(preferred: nil, screens: [builtin], forbidden: nil))
    }

    func testSnapsToAllFourEdgesOnExternalMonitor() {
        let screens = [external, builtin]
        let forbidden = DockAnchor(displayUUID: builtin.displayUUID, edge: .bottom)

        let topSnap = MagneticSnapEngine.nearestValidSnap(cursor: CGPoint(x: 960, y: 1070), screens: screens, forbidden: forbidden)
        XCTAssertEqual(topSnap?.anchor, DockAnchor(displayUUID: external.displayUUID, edge: .top))
        XCTAssertEqual(topSnap?.isHoveringForbiddenEdge, false)

        let bottomSnap = MagneticSnapEngine.nearestValidSnap(cursor: CGPoint(x: 960, y: 10), screens: screens, forbidden: forbidden)
        XCTAssertEqual(bottomSnap?.anchor, DockAnchor(displayUUID: external.displayUUID, edge: .bottom))

        let leftSnap = MagneticSnapEngine.nearestValidSnap(cursor: CGPoint(x: 12, y: 540), screens: screens, forbidden: forbidden)
        XCTAssertEqual(leftSnap?.anchor, DockAnchor(displayUUID: external.displayUUID, edge: .left))

        let rightSnap = MagneticSnapEngine.nearestValidSnap(cursor: CGPoint(x: 1910, y: 540), screens: screens, forbidden: forbidden)
        XCTAssertEqual(rightSnap?.anchor, DockAnchor(displayUUID: external.displayUUID, edge: .right))
    }

    func testExcludesNativeDockEdgeAndReportsHoverWarning() {
        let screens = [external, builtin]
        let forbidden = DockAnchor(displayUUID: builtin.displayUUID, edge: .bottom)

        // Cursor near bottom-left of built-in monitor (close to forbidden bottom edge)
        let snap = MagneticSnapEngine.nearestValidSnap(
            cursor: CGPoint(x: 350, y: -1095),
            screens: screens,
            forbidden: forbidden
        )
        XCTAssertNotNil(snap)
        XCTAssertNotEqual(snap?.anchor, forbidden)
        XCTAssertEqual(snap?.anchor, DockAnchor(displayUUID: builtin.displayUUID, edge: .left))
        XCTAssertEqual(snap?.isHoveringForbiddenEdge, true)
    }

    func testResolveValidAnchorRelocatesWhenConflictOccurs() {
        let screens = [external, builtin]
        let forbidden = DockAnchor(displayUUID: builtin.displayUUID, edge: .bottom)

        let resolved = MagneticSnapEngine.resolveValidAnchor(
            preferred: forbidden,
            screens: screens,
            forbidden: forbidden
        )
        XCTAssertNotNil(resolved)
        XCTAssertNotEqual(resolved?.0, forbidden)
        XCTAssertEqual(resolved?.0, DockAnchor(displayUUID: external.displayUUID, edge: .bottom))
    }

    func testTopEdgeStaysBelowMenuBar() {
        let dockSize = CGSize(width: 600, height: 64)
        let frame = MagneticSnapEngine.dockFrame(for: external, edge: .top, size: dockSize, margin: 6)
        XCTAssertLessThanOrEqual(frame.maxY, external.visibleFrame.maxY)
        XCTAssertEqual(frame.maxY, external.visibleFrame.maxY - 6, accuracy: 0.5)
    }

    func testCGRectToAppKitConversion() {
        let cgBuiltin = CGRect(x: 117, y: 1080, width: 1710, height: 1107)
        let converted = MagneticSnapEngine.cgRectToAppKit(cgBuiltin, primaryScreenHeight: 1080)
        XCTAssertEqual(converted, CGRect(x: 117, y: -1107, width: 1710, height: 1107))
    }

    func testLayoutMetricsShrinksForManyItemsWithoutOverflow() {
        let metrics = DockLayoutMetrics.compute(
            edge: .left,
            availableLength: 1020,
            itemCount: 30,
            dividerCount: 2,
            preferredIconSize: 36
        )
        XCTAssertLessThanOrEqual(metrics.contentSize.height, 1020)
        XCTAssertGreaterThanOrEqual(metrics.effectiveIconSize, 18)
    }

    func testSlimDefaultMetricsProportions() {
        let metrics = DockLayoutMetrics.compute(
            edge: .bottom,
            availableLength: 1900,
            itemCount: 28,
            dividerCount: 1,
            preferredIconSize: DockLayoutMetrics.defaultCustomIconSize
        )
        XCTAssertEqual(metrics.contentSize.height, 51)
        XCTAssertEqual(metrics.reservedThickness(margin: 6), 63)
    }

    func testSavedDockPreferenceDecodesLegacyDockAnchorJSON() throws {
        let legacyJSON = #"{"edge":"bottom","displayUUID":"EXT-UUID"}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(SavedDockPreference.self, from: legacyJSON)
        XCTAssertEqual(decoded.displayUUID, "EXT-UUID")
        XCTAssertEqual(decoded.edge, .bottom)
        XCTAssertNil(decoded.hardwareID)
        XCTAssertNil(decoded.localizedName)
        XCTAssertNil(decoded.isBuiltin)
    }

    func testResolveValidAnchorMatchesByHardwareIDWhenUUIDChanges() {
        let relocatedExternal = ScreenDescriptor(
            displayUUID: "EXT-UUID-NEW-PORT",
            localizedName: "Pixio PX248P",
            isBuiltin: false,
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050),
            hardwareID: "17167-633-1",
            isMainDisplay: true
        )
        let pref = SavedDockPreference(
            displayUUID: "EXT-UUID-OLD-PORT",
            hardwareID: "17167-633-1",
            localizedName: "Different Name",
            isBuiltin: false,
            edge: .right
        )
        let forbidden = DockAnchor(displayUUID: builtin.displayUUID, edge: .bottom)

        let resolved = MagneticSnapEngine.resolveValidAnchor(
            preference: pref,
            screens: [relocatedExternal, builtin],
            forbidden: forbidden
        )
        XCTAssertEqual(resolved?.0, DockAnchor(displayUUID: "EXT-UUID-NEW-PORT", edge: .right))
        XCTAssertEqual(resolved?.1, relocatedExternal)
    }

    func testResolveValidAnchorMatchesByNameAndKindWhenUUIDAndHardwareIDDiffer() {
        let namedExternal = ScreenDescriptor(
            displayUUID: "EXT-UUID-NEW",
            localizedName: "LG UltraFine",
            isBuiltin: false,
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050),
            hardwareID: "999-888-777",
            isMainDisplay: true
        )
        let pref = SavedDockPreference(
            displayUUID: "EXT-UUID-OLD",
            hardwareID: "111-222-333",
            localizedName: "LG UltraFine",
            isBuiltin: false,
            edge: .left
        )
        let resolved = MagneticSnapEngine.resolveValidAnchor(
            preference: pref,
            screens: [namedExternal, builtin],
            forbidden: nil
        )
        XCTAssertEqual(resolved?.0, DockAnchor(displayUUID: "EXT-UUID-NEW", edge: .left))
    }

    func testResolveValidAnchorMatchesByUniqueBuiltinFlagAsFinalFallback() {
        let renamedExternal = ScreenDescriptor(
            displayUUID: "EXT-NEW",
            localizedName: "External Renamed",
            isBuiltin: false,
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050),
            hardwareID: "111-111-111",
            isMainDisplay: true
        )
        let pref = SavedDockPreference(
            displayUUID: "EXT-OLD",
            hardwareID: "222-222-222",
            localizedName: "Old External",
            isBuiltin: false,
            edge: .top
        )
        let resolved = MagneticSnapEngine.resolveValidAnchor(
            preference: pref,
            screens: [renamedExternal, builtin],
            forbidden: nil
        )
        XCTAssertEqual(resolved?.0, DockAnchor(displayUUID: "EXT-NEW", edge: .top))
    }

    func testResolveValidAnchorFallsBackWhenSavedEdgeIsForbidden() {
        let pref = SavedDockPreference(
            displayUUID: builtin.displayUUID,
            hardwareID: nil,
            localizedName: builtin.localizedName,
            isBuiltin: true,
            edge: .bottom
        )
        let forbidden = DockAnchor(displayUUID: builtin.displayUUID, edge: .bottom)
        let resolved = MagneticSnapEngine.resolveValidAnchor(
            preference: pref,
            screens: [external, builtin],
            forbidden: forbidden
        )
        XCTAssertNotNil(resolved)
        XCTAssertNotEqual(resolved?.0, forbidden)
        XCTAssertEqual(resolved?.0, DockAnchor(displayUUID: external.displayUUID, edge: .bottom))
    }
}
