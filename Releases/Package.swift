// swift-tools-version:6.2
import PackageDescription

// Foundation only and apart from MacMetrics, so its tests run on Linux too.
let package = Package(
    name: "Releases",
    platforms: [.macOS(.v26)],
    products: [.library(name: "Releases", targets: ["Releases"])],
    targets: [
        .target(name: "Releases"),
        .testTarget(name: "ReleasesTests", dependencies: ["Releases"]),
    ]
)
