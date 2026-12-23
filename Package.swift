// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Lattice",
    platforms: [.macOS(.v26)],
    dependencies: [.package(url: "https://github.com/matrix-org/matrix-rust-components-swift.git", exact: "26.12.21")],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "LatticeKit", dependencies: [.product(name: "MatrixRustSDK", package: "matrix-rust-components-swift")]),
        .executableTarget(
            name: "Lattice",
            dependencies: ["LatticeKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .executableTarget(name: "Checks", dependencies: ["LatticeKit"], path: "Tests/LatticeKitTests"),
    ]
)
