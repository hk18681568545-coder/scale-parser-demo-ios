// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ScaleParserSDK",
    platforms: [
        .iOS(.v13),
        .macOS(.v10_15)
    ],
    products: [
        .library(name: "ScaleParserSDK", targets: ["ScaleParserSDK"])
    ],
    targets: [
        .target(
            name: "ScaleParserSDK",
            path: "Sources/ScaleParserSDK"
        )
    ]
)
