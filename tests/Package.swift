// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RelayTests",
    platforms: [
        .macOS(.v13)
    ],
    dependencies: [
        .package(path: "../shared/RelayShared"),
        .package(url: "https://github.com/apple/swift-protobuf.git", from: "1.28.0"),
    ],
    targets: [
        .executableTarget(
            name: "RelayTests",
            dependencies: [
                .product(name: "RelayShared", package: "RelayShared"),
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ]
        ),
    ]
)
