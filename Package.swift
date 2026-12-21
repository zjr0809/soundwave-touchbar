// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "TouchBarAudioVisualizer",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "TouchBarAudioVisualizer",
            targets: ["TouchBarAudioVisualizer"]
        )
    ],
    targets: [
        .target(
            name: "MediaRemoteShim",
            path: "Sources/MediaRemoteShim",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("CoreServices"),
                .linkedFramework("Foundation")
            ]
        ),
        .executableTarget(
            name: "TouchBarAudioVisualizer",
            dependencies: ["MediaRemoteShim"],
            path: "Sources/TouchBarAudioVisualizer",
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "TouchBarAudioVisualizerTests",
            dependencies: ["TouchBarAudioVisualizer"],
            path: "Tests/TouchBarAudioVisualizerTests"
        )
    ]
)
