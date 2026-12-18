// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tuckbar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Tuckbar"),
        .testTarget(name: "TuckbarTests", dependencies: ["Tuckbar"])
    ]
)
