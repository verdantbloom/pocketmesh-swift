// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "pocketmesh",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        // Not "PocketMesh": Xcode then mixes it up with the app, and the UI tests sometimes do not start.
        .library(name: "PocketMeshCore", targets: ["PocketMeshCore", "Feedback"]),
        .executable(name: "pmesh", targets: ["pmesh"]),
    ],
    targets: [
        .target(name: "PocketMeshCore"),
        .target(name: "PocketMeshConformance", dependencies: ["PocketMeshCore"]),
        .executableTarget(name: "pmesh", dependencies: ["PocketMeshCore", "PocketMeshConformance"]),
        .testTarget(name: "PocketMeshTests", dependencies: ["PocketMeshCore", "PocketMeshConformance", "Feedback"]),
        // The feedback form without its screens. Knows nothing about meshes, so that other apps can copy it.
        .target(name: "Feedback"),
        .testTarget(name: "FeedbackTests", dependencies: ["Feedback"]),
    ],
    swiftLanguageModes: [.v6]
)
