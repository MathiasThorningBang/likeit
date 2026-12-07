// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "likeit",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "likeit",
            path: "Sources/likeit",
            resources: [.copy("Web"), .copy("Fonts"), .copy("Images"), .copy("Templates")]
        ),
        .testTarget(name: "likeitTests", dependencies: ["likeit"], path: "Tests/likeitTests")
    ]
)
