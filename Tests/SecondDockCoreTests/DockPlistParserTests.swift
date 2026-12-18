import Foundation
import XCTest
@testable import SecondDockCore

final class DockPlistParserTests: XCTestCase {
    private let trashURL = URL(fileURLWithPath: "/Users/test/.Trash")

    func testParseAppsOthersSpacersFinderAndTrash() throws {
        let plist: [String: Any] = [
            "orientation": "left",
            "persistent-apps": [
                [
                    "tile-type": "file-tile",
                    "tile-data": [
                        "file-label": "Safari",
                        "bundle-identifier": "com.apple.Safari",
                        "file-data": ["_CFURLString": "file:///Applications/Safari.app/"]
                    ]
                ],
                [
                    "tile-type": "spacer-tile",
                    "tile-data": [:]
                ],
                [
                    "tile-type": "file-tile",
                    "tile-data": [
                        "file-label": "Notes",
                        "bundle-identifier": "com.apple.Notes",
                        "file-data": ["_CFURLString": "file:///Applications/Notes.app/"]
                    ]
                ]
            ],
            "persistent-others": [
                [
                    "tile-type": "directory-tile",
                    "tile-data": [
                        "file-label": "Downloads",
                        "file-data": ["_CFURLString": "file:///Users/test/Downloads/"]
                    ]
                ],
                [
                    "tile-type": "small-spacer-tile",
                    "tile-data": [:]
                ],
                [
                    "tile-type": "url-tile",
                    "tile-data": [
                        "file-label": "Apple",
                        "url": ["_CFURLString": "https://www.apple.com"]
                    ]
                ]
            ]
        ]

        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        XCTAssertEqual(DockPlistParser.parseOrientation(plistData: data), .left)

        let runningApps = [
            RunningAppInfo(
                bundleIdentifier: "com.apple.Safari",
                name: "Safari",
                bundleURL: URL(fileURLWithPath: "/Applications/Safari.app"),
                processIdentifier: 101
            ),
            RunningAppInfo(
                bundleIdentifier: "com.apple.Terminal",
                name: "Terminal",
                bundleURL: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                processIdentifier: 102
            ),
            RunningAppInfo(
                bundleIdentifier: DockPlistParser.selfBundleID,
                name: "SecondDock",
                bundleURL: URL(fileURLWithPath: "/Applications/SecondDock.app"),
                processIdentifier: 103
            )
        ]

        let existingPaths: Set<String> = [
            "/Applications/Safari.app",
            "/System/Applications/Notes.app",
            "/Users/test/Downloads"
        ]

        let snapshot = try DockPlistParser.parse(
            plistData: data,
            runningApps: runningApps,
            trashURL: trashURL,
            fileExists: { existingPaths.contains($0) },
            resolveBundleURL: { bundleID in
                if bundleID == "com.apple.Notes" {
                    return URL(fileURLWithPath: "/System/Applications/Notes.app")
                }
                if bundleID == DockPlistParser.finderBundleID {
                    return URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
                }
                return nil
            }
        )

        // Finder prepended + Safari + Notes
        XCTAssertEqual(snapshot.persistentApps.map(\.name), ["Finder", "Safari", "Notes"])
        XCTAssertTrue(snapshot.persistentApps[0].isRunning)
        XCTAssertTrue(snapshot.persistentApps[1].isRunning)
        XCTAssertFalse(snapshot.persistentApps[2].isRunning)
        XCTAssertEqual(snapshot.persistentApps[2].url.path, "/System/Applications/Notes.app")

        // Terminal should appear as running-only; SecondDock itself must be excluded
        XCTAssertEqual(snapshot.runningOnlyApps.map(\.name), ["Terminal"])

        // Downloads + Apple URL (spacer skipped)
        XCTAssertEqual(snapshot.persistentOthers.map(\.name), ["Downloads", "Apple"])
        XCTAssertFalse(snapshot.persistentOthers[0].isWebURL)
        XCTAssertTrue(snapshot.persistentOthers[1].isWebURL)

        // Trash always appended
        XCTAssertEqual(snapshot.trash.kind, .trash)
        XCTAssertEqual(snapshot.trash.url, trashURL)
    }

    func testParseOrientationDefaultsToBottom() throws {
        let plist: [String: Any] = ["persistent-apps": []]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        XCTAssertEqual(DockPlistParser.parseOrientation(plistData: data), .bottom)
    }

    func testParseLiveDictionaryMatchesCFPreferencesPath() {
        let dict: [String: Any] = [
            "orientation": "right",
            "persistent-apps": [
                [
                    "tile-type": "file-tile",
                    "tile-data": [
                        "file-label": "Safari",
                        "bundle-identifier": "com.apple.Safari",
                        "file-data": ["_CFURLString": "file:///Applications/Safari.app/"]
                    ]
                ]
            ]
        ]

        XCTAssertEqual(DockPlistParser.parseOrientation(dictionary: dict), .right)
        let snapshot = DockPlistParser.parse(
            dictionary: dict,
            runningApps: [],
            trashURL: trashURL,
            fileExists: { $0 == "/Applications/Safari.app" },
            resolveBundleURL: { _ in nil }
        )
        XCTAssertEqual(snapshot.persistentApps.map(\.name), ["Finder", "Safari"])
        XCTAssertEqual(snapshot.trash.kind, .trash)
    }
}
