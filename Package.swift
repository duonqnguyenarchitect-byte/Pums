// swift-tools-version: 6.0
// Chỉ để chạy test phần lõi trên macOS mà không cần Simulator: `swift test`
import PackageDescription

let package = Package(
    name: "PumsCore",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "PumsCore", path: "Shared/Core"),
        .testTarget(name: "PumsCoreTests", dependencies: ["PumsCore"], path: "Tests"),
    ],
    swiftLanguageModes: [.v5]
)
