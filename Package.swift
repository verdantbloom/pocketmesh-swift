// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "pocketmesh",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        // Not "PocketMesh": Xcode then mixes it up with the app, and the UI tests sometimes do not start.
        .library(name: "PocketMeshCore", targets: ["PocketMeshCore"]),
        .executable(name: "pmesh", targets: ["pmesh"]),
    ],
    targets: [
        .target(name: "PocketMeshCore"),
        .target(name: "PocketMeshConformance", dependencies: ["PocketMeshCore"]),
        .executableTarget(name: "pmesh", dependencies: ["PocketMeshCore", "PocketMeshConformance"]),
        .testTarget(name: "PocketMeshTests", dependencies: ["PocketMeshCore", "PocketMeshConformance"]),
    ],
    swiftLanguageModes: [.v6]
)
