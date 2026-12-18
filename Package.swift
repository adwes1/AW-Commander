// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "AW-Commander", platforms: [.macOS(.v14)], targets: [
    .target(name: "Core"),
    .executableTarget(name: "Commander", dependencies: ["Core"]),
    .testTarget(name: "CoreTests", dependencies: ["Core"])
])
