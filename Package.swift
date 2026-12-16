// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "StellariumBridge",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "CelestialCoordinates",
            targets: ["CelestialCoordinates"]
        ),
        .library(
            name: "StellariumURI",
            targets: ["StellariumURI"]
        ),
        .library(
            name: "StellariumClient",
            targets: ["StellariumClient"]
        ),
        .executable(
            name: "stellarium-bridge",
            targets: ["StellariumBridgeCLI"]
        ),
        .executable(
            name: "StellariumBridgeApp",
            targets: ["StellariumBridgeApp"]
        )
    ],
    targets: [
        .target(
            name: "CelestialCoordinates",
            path: "Packages/CelestialCoordinates/Sources/CelestialCoordinates",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "StellariumURI",
            dependencies: ["CelestialCoordinates"],
            path: "Packages/StellariumURI/Sources/StellariumURI",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "StellariumClient",
            dependencies: ["CelestialCoordinates"],
            path: "Packages/StellariumClient/Sources/StellariumClient",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "StellariumBridgeCLI",
            dependencies: [
                "CelestialCoordinates",
                "StellariumURI",
                "StellariumClient"
            ],
            path: "CLI/Sources/StellariumBridgeCLI",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "StellariumBridgeApp",
            dependencies: [
                "CelestialCoordinates",
                "StellariumURI",
                "StellariumClient"
            ],
            path: "App/Sources/StellariumBridgeApp",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "CelestialCoordinatesTests",
            dependencies: ["CelestialCoordinates"],
            path: "Tests/Unit/CelestialCoordinatesTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "StellariumURITests",
            dependencies: ["StellariumURI", "CelestialCoordinates"],
            path: "Tests/Unit/StellariumURITests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "StellariumClientTests",
            dependencies: ["StellariumClient", "CelestialCoordinates"],
            path: "Tests/Integration/StellariumClientTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "StellariumLiveIntegrationTests",
            dependencies: ["StellariumClient", "CelestialCoordinates"],
            path: "Tests/Integration/StellariumLiveIntegrationTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "StellariumBridgeAppTests",
            dependencies: [
                "StellariumBridgeApp",
                "CelestialCoordinates",
                "StellariumURI",
                "StellariumClient"
            ],
            path: "Tests/UI/StellariumBridgeAppTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
