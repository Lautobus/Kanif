// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Kanif",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Updates (see Sources/Kanif/Updates.swift and DEVELOPMENT.md, "Updates and releases").
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "Kanif",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Kanif",
            linkerSettings: [
                // build.sh puts Sparkle.framework in Kanif.app/Contents/Frameworks. Kanif finds it
                // there; the tool apps (Contents/Helpers/<Name>.app, same executable) four levels up.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                              "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../../../../Frameworks"]),
            ]
        ),
        // `swift test`: Kanif's logic on files made for the test, in a temporary folder. Never the
        // screen, a permission, a real list or a real download (DEVELOPMENT.md, "Tests").
        .testTarget(
            name: "KanifTests",
            dependencies: ["Kanif"],
            path: "Tests/KanifTests"
        ),
    ]
)
