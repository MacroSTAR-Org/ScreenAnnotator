// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScreenAnnotator",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ScreenAnnotator", targets: ["ScreenAnnotator"])
    ],
    targets: [
        .executableTarget(
            name: "ScreenAnnotator",
            path: "Sources/ScreenAnnotator",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ScreenCaptureKit")
            ]
        ),
        .testTarget(name: "ScreenAnnotatorTests", dependencies: ["ScreenAnnotator"])
    ]
)
