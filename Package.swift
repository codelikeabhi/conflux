// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Conflux",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ConfluxKit"),
        .executableTarget(name: "conflux", dependencies: ["ConfluxKit"]),
        .executableTarget(name: "ConfluxMenu", dependencies: ["ConfluxKit"]),
        .testTarget(name: "ConfluxKitTests", dependencies: ["ConfluxKit"])
    ]
)
