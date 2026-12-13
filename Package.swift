// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "F75Studio",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "F75Studio",
            path: "Sources/F75Studio",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
            ]
        )
    ]
)
