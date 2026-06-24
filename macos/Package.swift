// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RelayMac",
    platforms: [
        .macOS(.v13)
    ],
    dependencies: [
        .package(path: "../common/shared/RelayShared"),
    ],
    targets: [
        .executableTarget(
            name: "RelayApp",
            dependencies: [
                .product(name: "RelayShared", package: "RelayShared"),
            ]
        ),
        .testTarget(
            name: "RelayAppTests",
            dependencies: [
                "RelayApp",
                .product(name: "RelayShared", package: "RelayShared"),
            ]
        ),
    ]
)
