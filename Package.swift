// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AppHop",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "AppHop",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/AppHop"
        ),
    ]
)
