// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SecondDock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SecondDockCore",
            targets: ["SecondDockCore"]
        ),
        .executable(
            name: "SecondDockApp",
            targets: ["SecondDockApp"]
        )
    ],
    targets: [
        .target(
            name: "SecondDockCore",
            path: "Sources/SecondDockCore"
        ),
        .executableTarget(
            name: "SecondDockApp",
            dependencies: ["SecondDockCore"],
            path: "Sources/SecondDockApp"
        ),
        .testTarget(
            name: "SecondDockCoreTests",
            dependencies: ["SecondDockCore"],
            path: "Tests/SecondDockCoreTests"
        )
    ]
)
