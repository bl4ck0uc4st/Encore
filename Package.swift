// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Encore",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Encore",
            path: "Sources/Encore"
        ),
        .testTarget(
            name: "EncoreTests",
            dependencies: ["Encore"],
            path: "Tests/EncoreTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
