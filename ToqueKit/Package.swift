// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ToqueKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "ToqueKit", targets: ["ToqueKit"]),
    ],
    targets: [
        .target(name: "ToqueKit"),
        .testTarget(name: "ToqueKitTests", dependencies: ["ToqueKit"]),
    ],
    swiftLanguageModes: [.v6]
)
