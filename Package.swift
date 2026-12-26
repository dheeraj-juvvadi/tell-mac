// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TELL",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "TELL", targets: ["TELL"])],
    targets: [
        .executableTarget(
            name: "TELL",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ]
        ),
        .testTarget(name: "TELLTests", dependencies: ["TELL"]),
    ]
)
