// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Kanif",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Kanif", path: "Sources/Kanif")
    ]
)
