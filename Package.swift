// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DatilCertificates",
    platforms: [.iOS(.v15)],
    products: [.library(name: "DatilCertificates", targets: ["DatilCertificates"])],
    dependencies: [
        .package(url: "https://github.com/aws-amplify/amplify-ui-swift-liveness", exact: "1.6.0"),
        .package(url: "https://github.com/aws-amplify/amplify-swift", exact: "2.63.1"),
        // The host app resolves the whole graph and ignores this package's Package.resolved.
        // Later releases of these two break the liveness camera's build under Xcode 26.1.
        .package(url: "https://github.com/apple/swift-log.git", exact: "1.15.1"),
        .package(url: "https://github.com/awslabs/aws-crt-swift", exact: "0.64.3")
    ],
    targets: [
        .binaryTarget(name: "datil", path: "DatilSign.xcframework"),
        .target(name: "DatilCertificates", dependencies: [
            .target(name: "datil", condition: .when(platforms: [.iOS])),
            .product(name: "FaceLiveness", package: "amplify-ui-swift-liveness",
                     condition: .when(platforms: [.iOS])),
            .product(name: "AWSPluginsCore", package: "amplify-swift", condition: .when(platforms: [.iOS])),
            .product(name: "Logging", package: "swift-log", condition: .when(platforms: [.iOS])),
            .product(name: "AwsCommonRuntimeKit", package: "aws-crt-swift", condition: .when(platforms: [.iOS]))
        ], linkerSettings: [
            .linkedLibrary("c++", .when(platforms: [.iOS])),
            .linkedLibrary("iconv", .when(platforms: [.iOS])),
            .linkedLibrary("z", .when(platforms: [.iOS]))
        ]),
        .testTarget(name: "DatilCertificatesTests", dependencies: ["DatilCertificates"])
    ]
)
