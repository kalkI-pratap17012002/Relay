// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RelayiOS",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .library(name: "RelayiOS", targets: ["RelayiOS"]),
    ],
    dependencies: [
        .package(path: "../common/shared/RelayShared"),
    ],
    targets: [
        .target(
            name: "RelayiOS",
            dependencies: [
                .product(name: "RelayShared", package: "RelayShared"),
            ]
        ),
        .executableTarget(
            name: "RelayiOSTests",
            dependencies: [
                "RelayiOS",
                .product(name: "RelayShared", package: "RelayShared"),
            ],
            path: "Tests/RelayiOSTests"
        ),
    ]
)
