import CoreGraphics
import XCTest
@testable import SecondDockCore

final class FullscreenDetectorTests: XCTestCase {
    private let screenCG = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    func testNativeFullscreenSpaceMatchesTargetDisplayOnly() {
        let spaces = [
            DisplaySpaceInfo(displayIdentifier: "EXT-UUID", currentSpaceType: 4),
            DisplaySpaceInfo(displayIdentifier: "BUILTIN-UUID", currentSpaceType: 0)
        ]
        XCTAssertTrue(FullscreenDetector.isNativeFullscreenSpace(targetDisplayUUID: "EXT-UUID", displaySpaces: spaces))
        XCTAssertFalse(FullscreenDetector.isNativeFullscreenSpace(targetDisplayUUID: "BUILTIN-UUID", displaySpaces: spaces))
    }

    func testNativeFullscreenSpaceHandlesMainFallback() {
        let spaces = [DisplaySpaceInfo(displayIdentifier: "Main", currentSpaceType: 4)]
        XCTAssertTrue(FullscreenDetector.isNativeFullscreenSpace(targetDisplayUUID: "ANY-UUID", displaySpaces: spaces))

        let normalSpaces = [DisplaySpaceInfo(displayIdentifier: "Main", currentSpaceType: 0)]
        XCTAssertFalse(FullscreenDetector.isNativeFullscreenSpace(targetDisplayUUID: "ANY-UUID", displaySpaces: normalSpaces))
    }

    func testDetectsBorderlessWindowCoveringFullScreen() {
        let windows = [
            WindowOverlayInfo(
                ownerName: "Google Chrome",
                ownerPID: 500,
                layer: 0,
                alpha: 1.0,
                boundsCG: CGRect(x: 0, y: 0, width: 1920, height: 1080)
            )
        ]
        XCTAssertTrue(
            FullscreenDetector.hasFullscreenWindowCovering(
                screenFrameCG: screenCG,
                windows: windows,
                ignoringPID: 999
            )
        )
    }

    func testDoesNotTriggerForMaximizedOrRectangleGappedWindows() {
        let windows = [
            WindowOverlayInfo(
                ownerName: "PairPocket",
                ownerPID: 501,
                layer: 0,
                alpha: 1.0,
                boundsCG: CGRect(x: 0, y: 30, width: 1920, height: 1050)
            ),
            WindowOverlayInfo(
                ownerName: "Antigravity",
                ownerPID: 502,
                layer: 0,
                alpha: 1.0,
                boundsCG: CGRect(x: 0, y: 30, width: 1920, height: 986)
            )
        ]
        XCTAssertFalse(
            FullscreenDetector.hasFullscreenWindowCovering(
                screenFrameCG: screenCG,
                windows: windows,
                ignoringPID: 999
            )
        )
    }

    func testIgnoresDockLayerOwnPIDAndTransparentWindows() {
        let windows = [
            WindowOverlayInfo(
                ownerName: "Dock",
                ownerPID: 100,
                layer: 20,
                alpha: 1.0,
                boundsCG: CGRect(x: 0, y: 0, width: 1920, height: 1080)
            ),
            WindowOverlayInfo(
                ownerName: "CustomApp",
                ownerPID: 999,
                layer: 0,
                alpha: 1.0,
                boundsCG: CGRect(x: 0, y: 0, width: 1920, height: 1080)
            ),
            WindowOverlayInfo(
                ownerName: "TransparentOverlay",
                ownerPID: 600,
                layer: 0,
                alpha: 0.0,
                boundsCG: CGRect(x: 0, y: 0, width: 1920, height: 1080)
            )
        ]
        XCTAssertFalse(
            FullscreenDetector.hasFullscreenWindowCovering(
                screenFrameCG: screenCG,
                windows: windows,
                ignoringPID: 999
            )
        )
    }
}
