// swift-tools-version: 5.9
// HoldlineCore holds every game rule: balance data, the deterministic lane
// simulation, permanent progression and the economy. It has no UI and builds
// on macOS, iOS and Linux, so the rules can be tested and balanced headless.
import PackageDescription

let package = Package(
    name: "HoldlineCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HoldlineCore", targets: ["HoldlineCore"]),
        .executable(name: "BalanceBot", targets: ["BalanceBot"]),
    ],
    targets: [
        .target(
            name: "HoldlineCore",
            resources: [.copy("Resources/balance.json")]
        ),
        .executableTarget(
            name: "BalanceBot",
            dependencies: ["HoldlineCore"]
        ),
        .testTarget(
            name: "HoldlineCoreTests",
            dependencies: ["HoldlineCore"]
        ),
    ]
)
