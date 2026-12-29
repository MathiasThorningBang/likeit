// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "likeit",
    platforms: [.macOS(.v14)],
    dependencies: [
        // The downloaded app's updater. build.sh puts its framework in the app and signs it.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")
    ],
    targets: [
        .executableTarget(
            name: "likeit",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/likeit",
            resources: [.copy("Web"), .copy("Fonts"), .copy("Images"), .copy("Templates")],
            // Where Sparkle.framework is: beside the binary for `swift run`, and in the
            // app's Frameworks folder.
            linkerSettings: [.unsafeFlags([
                "-Xlinker", "-rpath", "-Xlinker", "@loader_path",
                "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
            ])]
        ),
        .testTarget(name: "likeitTests", dependencies: ["likeit"], path: "Tests/likeitTests")
    ]
)
