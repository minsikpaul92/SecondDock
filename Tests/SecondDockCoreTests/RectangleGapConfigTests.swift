import CoreGraphics
import XCTest
@testable import SecondDockCore

final class RectangleGapConfigTests: XCTestCase {
    private let mainScreen = ScreenDescriptor(
        displayUUID: "MAIN-UUID",
        localizedName: "Pixio PX248P",
        isBuiltin: false,
        frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050),
        hardwareID: "17167-633-1",
        isMainDisplay: true
    )

    private let secondaryScreen = ScreenDescriptor(
        displayUUID: "SECONDARY-UUID",
        localizedName: "Built-in Retina Display",
        isBuiltin: true,
        frame: CGRect(x: 117, y: -1107, width: 1710, height: 1107),
        visibleFrame: CGRect(x: 117, y: -1052, width: 1710, height: 1018.5),
        hardwareID: "1552-41045-4251086178",
        isMainDisplay: false
    )

    func testComputesMainScreenGapForAllFourEdgesAndRoundsUp() {
        XCTAssertEqual(
            RectangleGapConfig.compute(screen: mainScreen, edge: .bottom, reservedThickness: 63.2),
            RectangleGapConfig(top: 0, bottom: 64, left: 0, right: 0, mainScreenOnly: true)
        )
        XCTAssertEqual(
            RectangleGapConfig.compute(screen: mainScreen, edge: .top, reservedThickness: 63.0),
            RectangleGapConfig(top: 63, bottom: 0, left: 0, right: 0, mainScreenOnly: true)
        )
        XCTAssertEqual(
            RectangleGapConfig.compute(screen: mainScreen, edge: .left, reservedThickness: 58.1),
            RectangleGapConfig(top: 0, bottom: 0, left: 59, right: 0, mainScreenOnly: true)
        )
        XCTAssertEqual(
            RectangleGapConfig.compute(screen: mainScreen, edge: .right, reservedThickness: 60.5),
            RectangleGapConfig(top: 0, bottom: 0, left: 0, right: 61, mainScreenOnly: true)
        )
    }

    func testReturnsNilForSecondaryDisplayOrNonPositiveThickness() {
        XCTAssertNil(RectangleGapConfig.compute(screen: secondaryScreen, edge: .bottom, reservedThickness: 64))
        XCTAssertNil(RectangleGapConfig.compute(screen: mainScreen, edge: .bottom, reservedThickness: 0))
        XCTAssertNil(RectangleGapConfig.compute(screen: mainScreen, edge: .bottom, reservedThickness: -5))
    }
}
