// swift-tools-version:5.9
// Serve solo a collaudare i calcoli (swift test). L'app si genera da project.yml.
import PackageDescription
let package = Package(
    name: "Core",
    targets: [
        .target(name: "Core", path: "Sources/Core"),
        .testTarget(name: "CoreTests", dependencies: ["Core"], path: "Tests/CoreTests"),
    ])
