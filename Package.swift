// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TamilApp",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "TamilCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "TamilApp", dependencies: ["TamilCore"]),
        .testTarget(name: "TamilCoreTests", dependencies: ["TamilCore"]),
    ],
    swiftLanguageModes: [.v5]
)
