// swift-tools-version: 5.7
import PackageDescription

let package = Package(name: "HubCore", targets: [
    .target(name: "HubCore", path: "Sources/Core"),
    .testTarget(name: "HubCoreTests", dependencies: ["HubCore"], path: "Tests")
])
