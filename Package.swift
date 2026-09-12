// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "Notchda",
    defaultLocalization: "ko",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Notchda", targets: ["Notchda"])
    ],
    targets: [
        .executableTarget(
            name: "Notchda",
            path: "Sources/Notchda"
        ),
        .testTarget(
            name: "NotchdaTests",
            dependencies: ["Notchda"],
            path: "Tests/NotchdaTests"
        )
    ]
)
