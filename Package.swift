// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "EndorfyControl",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "EndorfyCore",
            path: "Sources/EndorfyCore"
        ),
        .executableTarget(
            name: "ENDORFY",
            dependencies: ["EndorfyCore"],
            path: "Sources/ENDORFY",
            resources: [.copy("Resources")]
        ),
        .testTarget(
            name: "EndorfyCoreTests",
            dependencies: ["EndorfyCore"],
            path: "Tests/EndorfyCoreTests"
        ),
    ]
)
