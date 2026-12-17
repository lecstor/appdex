// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Appdex",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Appdex", targets: ["Appdex"]),
    ],
    targets: [
        .target(name: "AppdexCore"),
        .executableTarget(
            name: "Appdex",
            dependencies: ["AppdexCore"]
        ),
        .testTarget(
            name: "AppdexCoreTests",
            dependencies: ["AppdexCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
