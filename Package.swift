// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "ThingsReminders",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ThingsRemindersCore",
            targets: ["ThingsRemindersCore"]
        ),
        .executable(
            name: "ThingsReminders",
            targets: ["ThingsReminders"]
        )
    ],
    targets: [
        .target(
            name: "ThingsRemindersCore",
            path: "Sources/ThingsRemindersCore"
        ),
        .executableTarget(
            name: "ThingsReminders",
            dependencies: ["ThingsRemindersCore"],
            path: "Sources/ThingsReminders"
        ),
        .testTarget(
            name: "ThingsRemindersTests",
            dependencies: ["ThingsRemindersCore"],
            path: "Tests/ThingsRemindersTests"
        )
    ]
)
