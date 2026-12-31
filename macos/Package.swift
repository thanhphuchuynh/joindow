// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Joindow",
    platforms: [.macOS(.v14)],
    targets: [
        // File edits and pure logic. No UI in here.
        .target(name: "JoindowCore"),
        // The menu bar app.
        .executableTarget(name: "Joindow", dependencies: ["JoindowCore"]),
        // Runs every edit on generated files. Works without Xcode.
        .executableTarget(name: "JoindowCheck", dependencies: ["JoindowCore"]),
    ],
    swiftLanguageModes: [.v5]
)
