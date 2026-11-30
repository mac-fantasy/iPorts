// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "iPorts",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "iPorts", targets: ["iPorts"])],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        .target(name: "PowerSupport", path: "src/PowerSupport"),
        .target(
            name: "PortsCore", dependencies: ["PowerSupport"], path: "src/PortsCore",
            resources: [.copy("Resources/ModelArtwork"), .copy("Resources/MacCatalog.json")]),
        .executableTarget(
            name: "iPorts",
            dependencies: ["PortsCore", "PowerSupport", .product(name: "Sparkle", package: "Sparkle")],
            path: "src/iPorts",
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]),
        .executableTarget(
            name: "iPortsPowerHelper", dependencies: ["PowerSupport"], path: "src/iPortsPowerHelper"),
        .testTarget(
            name: "PowerSupportTests", dependencies: ["PowerSupport"], path: "tests/PowerSupportTests"),
        .testTarget(name: "PortsCoreTests", dependencies: ["PortsCore"], path: "tests/PortsCoreTests"),
        .testTarget(name: "iPortsTests", dependencies: ["iPorts", "PortsCore"], path: "tests/iPortsTests"),
    ]
)
