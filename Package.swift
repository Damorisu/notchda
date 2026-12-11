// swift-tools-version: 6.2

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
            path: "Sources/Notchda",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances")
            ]
        ),
        .testTarget(
            name: "NotchdaTests",
            dependencies: ["Notchda"],
            path: "Tests/NotchdaTests",
            swiftSettings: [
                .defaultIsolation(MainActor.self)
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
