// swift-tools-version: 6.4
// Pure Foundation domain logic, so its tests run on macOS with `swift test`.

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "BabyTabsCore",
    platforms: [.macOS(.v14), .iOS(.v18)],
    products: [
        .library(name: "BabyTabsCore", targets: ["BabyTabsCore"])
    ],
    targets: [
        .target(name: "BabyTabsCore", swiftSettings: swiftSettings),
        .testTarget(name: "BabyTabsCoreTests", dependencies: ["BabyTabsCore"], swiftSettings: swiftSettings),
    ]
)
