// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AppHop",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AppHop", path: "Sources/AppHop")
    ]
)
