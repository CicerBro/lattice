// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Lattice",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "LatticeMedia", type: .dynamic, targets: ["LatticeMedia"]),
        .executable(name: "Lattice", targets: ["Lattice"]),
        .executable(name: "Checks", targets: ["Checks"]),
    ],
    dependencies: [
        .package(url: "https://github.com/livekit/client-sdk-swift.git", exact: "2.21.0"),
        .package(url: "https://github.com/matrix-org/matrix-rust-components-swift.git", exact: "26.12.21"),
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.1"),
    ],
    targets: [
        // Loaded by the app only after an explicit Join. Keep WebRTC off the chat link line.
        .target(name: "MediaBridge"),
        .target(name: "LatticeMedia",
                dependencies: ["MediaBridge", .product(name: "LiveKit", package: "client-sdk-swift")]),
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "LatticeKit", dependencies: [.product(name: "MatrixRustSDK", package: "matrix-rust-components-swift")]),
        .executableTarget(
            name: "Lattice",
            dependencies: ["LatticeKit", "MediaBridge", .product(name: "Sparkle", package: "Sparkle")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "Checks", dependencies: ["LatticeKit"], path: "Tests/LatticeKitTests"),
    ]
)
