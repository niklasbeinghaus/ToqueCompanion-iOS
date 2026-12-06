// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ToqueKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "ToqueKit", targets: ["ToqueKit"]),
        .executable(name: "toque-probe", targets: ["toque-probe"]),
    ],
    targets: [
        .target(name: "ToqueKit"),
        .executableTarget(name: "toque-probe", dependencies: ["ToqueKit"]),
        .testTarget(name: "ToqueKitTests", dependencies: ["ToqueKit"]),
    ],
    swiftLanguageModes: [.v6]
)
