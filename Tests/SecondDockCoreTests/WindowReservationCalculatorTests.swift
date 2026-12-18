import CoreGraphics
import XCTest
@testable import SecondDockCore

final class WindowReservationCalculatorTests: XCTestCase {
    private let screenCG = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let visibleCG = CGRect(x: 0, y: 30, width: 1920, height: 1050)
    private let reserved: CGFloat = 63 // 51pt dock + 6pt*2 margins

    func testClampsMaximizedWindowForBottomDock() {
        let maximized = CGRect(x: 0, y: 30, width: 1920, height: 1050)
        let clamped = WindowReservationCalculator.clampedWindowFrame(
            windowFrameCG: maximized,
            screenFrameCG: screenCG,
            visibleFrameCG: visibleCG,
            edge: .bottom,
            reservedThickness: reserved
        )
        XCTAssertEqual(clamped, CGRect(x: 0, y: 30, width: 1920, height: 987))
    }

    func testClampsMaximizedWindowForTopDock() {
        let maximized = CGRect(x: 0, y: 30, width: 1920, height: 1050)
        let clamped = WindowReservationCalculator.clampedWindowFrame(
            windowFrameCG: maximized,
            screenFrameCG: screenCG,
            visibleFrameCG: visibleCG,
            edge: .top,
            reservedThickness: reserved
        )
        XCTAssertEqual(clamped, CGRect(x: 0, y: 93, width: 1920, height: 987))
    }

    func testClampsMaximizedWindowForLeftAndRightDock() {
        let maximized = CGRect(x: 0, y: 30, width: 1920, height: 1050)
        let leftClamped = WindowReservationCalculator.clampedWindowFrame(
            windowFrameCG: maximized,
            screenFrameCG: screenCG,
            visibleFrameCG: visibleCG,
            edge: .left,
            reservedThickness: reserved
        )
        XCTAssertEqual(leftClamped, CGRect(x: 63, y: 30, width: 1857, height: 1050))

        let rightClamped = WindowReservationCalculator.clampedWindowFrame(
            windowFrameCG: maximized,
            screenFrameCG: screenCG,
            visibleFrameCG: visibleCG,
            edge: .right,
            reservedThickness: reserved
        )
        XCTAssertEqual(rightClamped, CGRect(x: 0, y: 30, width: 1857, height: 1050))
    }

    func testReturnsNilWhenWindowDoesNotOverlapOrIsOnOtherMonitor() {
        let nonOverlapping = CGRect(x: 100, y: 80, width: 1200, height: 800)
        XCTAssertNil(
            WindowReservationCalculator.clampedWindowFrame(
                windowFrameCG: nonOverlapping,
                screenFrameCG: screenCG,
                visibleFrameCG: visibleCG,
                edge: .bottom,
                reservedThickness: reserved
            )
        )

        let otherMonitorWindow = CGRect(x: 117, y: 1120, width: 1400, height: 900)
        XCTAssertNil(
            WindowReservationCalculator.clampedWindowFrame(
                windowFrameCG: otherMonitorWindow,
                screenFrameCG: screenCG,
                visibleFrameCG: visibleCG,
                edge: .bottom,
                reservedThickness: reserved
            )
        )
    }

    func testSkipsNativeFullscreenWindow() {
        let fullscreen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        XCTAssertNil(
            WindowReservationCalculator.clampedWindowFrame(
                windowFrameCG: fullscreen,
                screenFrameCG: screenCG,
                visibleFrameCG: visibleCG,
                edge: .bottom,
                reservedThickness: reserved
            )
        )
    }

    func testAppKitToCGRoundTrip() {
        let appKitFrame = CGRect(x: 117, y: -1107, width: 1710, height: 1107)
        let cg = MagneticSnapEngine.appKitRectToCG(appKitFrame, primaryScreenHeight: 1080)
        XCTAssertEqual(cg, CGRect(x: 117, y: 1080, width: 1710, height: 1107))
        let back = MagneticSnapEngine.cgRectToAppKit(cg, primaryScreenHeight: 1080)
        XCTAssertEqual(back, appKitFrame)
    }

    func testRectangleShiftCmdEnterAndBottomHalfOnExternalMonitor() {
        // Rectangle Shift+Cmd+Enter maximizes to full visibleFrame (0, 30, 1920, 1050)
        let rectangleMaximize = CGRect(x: 0, y: 30, width: 1920, height: 1050)
        let clampedMax = WindowReservationCalculator.clampedWindowFrame(
            windowFrameCG: rectangleMaximize,
            screenFrameCG: screenCG,
            visibleFrameCG: visibleCG,
            edge: .bottom,
            reservedThickness: reserved
        )
        XCTAssertEqual(clampedMax, CGRect(x: 0, y: 30, width: 1920, height: 987))

        // Rectangle bottom-half tiling (0, 555, 1920, 525) also stops above SecondDock
        let rectangleBottomHalf = CGRect(x: 0, y: 555, width: 1920, height: 525)
        let clampedHalf = WindowReservationCalculator.clampedWindowFrame(
            windowFrameCG: rectangleBottomHalf,
            screenFrameCG: screenCG,
            visibleFrameCG: visibleCG,
            edge: .bottom,
            reservedThickness: reserved
        )
        XCTAssertEqual(clampedHalf, CGRect(x: 0, y: 555, width: 1920, height: 462))
    }
}
