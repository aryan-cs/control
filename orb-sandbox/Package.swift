// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SiriOrbDemo",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        .executableTarget(
            name: "SiriOrbDemo",
            path: "Sources",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
