// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kumo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Kumo",
            path: "Sources/Kumo"
        ),
        .testTarget(
            name: "KumoTests",
            dependencies: ["Kumo"],
            path: "Tests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
