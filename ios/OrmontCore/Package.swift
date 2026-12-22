// swift-tools-version: 6.0
import PackageDescription

// The Rust core as a Swift package. `scripts/build-core.sh` writes the framework and the Swift
// file; both are committed so that building the app needs Xcode only.
let package = Package(
    name: "OrmontCore",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "OrmontCore", targets: ["OrmontCore"])
    ],
    targets: [
        .binaryTarget(name: "OrmontCoreFFI", path: "OrmontCoreFFI.xcframework"),
        .target(name: "OrmontCore", dependencies: ["OrmontCoreFFI"]),
    ]
)
