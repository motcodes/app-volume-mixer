// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AppVolumeMixer",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "AppVolumeMixer", targets: ["AppVolumeMixer"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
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
            dependencies: ["MixerCore", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/AppVolumeMixer",
            // build.sh embeds Sparkle.framework in Contents/Frameworks.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "MixerCoreTests",
            dependencies: ["MixerCore"],
            path: "Tests/MixerCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
