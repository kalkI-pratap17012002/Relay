// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RelayShared",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .library(name: "RelayShared", targets: ["RelayShared"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-protobuf.git", from: "1.28.0"),
    ],
    targets: [
        .target(
            name: "RelayShared",
            dependencies: [
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ]
        ),
        .testTarget(
            name: "RelaySharedTests",
            dependencies: ["RelayShared"]
        ),
    ]
)
