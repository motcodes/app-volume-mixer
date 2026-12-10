// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AppVolumeMixer",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "AppVolumeMixer", targets: ["AppVolumeMixer"]),
    ],
    targets: [
        .target(
            name: "MixerCore",
            path: "Sources/MixerCore",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "AppVolumeMixer",
            dependencies: ["MixerCore"],
            path: "Sources/AppVolumeMixer"
        ),
        .testTarget(
            name: "MixerCoreTests",
            dependencies: ["MixerCore"],
            path: "Tests/MixerCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
