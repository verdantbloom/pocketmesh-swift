// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "pocketmesh",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PocketMesh", targets: ["PocketMeshCore"]),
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
