// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ImagePlaygroundTester",
    platforms: [
        .macOS("15.4")
    ],
    targets: [
        .executableTarget(
            name: "ImagePlaygroundTester",
            path: "Sources"
        )
    ]
)
