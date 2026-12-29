// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DoS",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DoS", targets: ["DoSApp"])
    ],
    targets: [
        .executableTarget(
            name: "DoSApp",
            path: "Sources/DoSApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "DoSTests",
            dependencies: ["DoSApp"],
            path: "Tests/DoSTests"
        )
    ]
)
