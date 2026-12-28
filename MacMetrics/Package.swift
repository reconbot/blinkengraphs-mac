// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "MacMetrics",
    platforms: [.macOS(.v26)],
    products: [.library(name: "MacMetrics", targets: ["MacMetrics"])],
    dependencies: [
        // Keep in step with project.yml's BlinkengraphsKit version.
        .package(url: "https://github.com/reconbot/blinkengraphs-kit", revision: "5a8b4433c702f6491419f9f8ad919649e693562f")
    ],
    targets: [
        .target(name: "MacMetrics", dependencies: [.product(name: "BlinkengraphsCore", package: "blinkengraphs-kit")]),
        .testTarget(name: "MacMetricsTests", dependencies: ["MacMetrics"]),
    ]
)
