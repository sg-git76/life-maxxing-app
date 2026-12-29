// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PlannerCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PlannerCore", targets: ["PlannerCore"]),
        .library(name: "PlannerStore", targets: ["PlannerStore"]),
    ],
    targets: [
        // The rules. Imports only Foundation.
        .target(name: "PlannerCore"),
        // Saves the planner with SwiftData.
        .target(name: "PlannerStore", dependencies: ["PlannerCore"]),
        .testTarget(name: "PlannerCoreTests", dependencies: ["PlannerCore"]),
        .testTarget(name: "PlannerStoreTests", dependencies: ["PlannerStore"]),
    ]
)
