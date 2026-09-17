// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Tasktip",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(
            name: "Tasktip",
            targets: ["Tasktip"]
        ),
    ],
    targets: [
        .executableTarget(
            name: "Tasktip",
            path: "Sources/Taskbar"
        ),
        .testTarget(
            name: "TasktipTests",
            dependencies: ["Tasktip"]
        ),
    ]
)
