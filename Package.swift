// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnimeStream",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "AnimeStream", targets: ["AnimeStream"])
    ],
    targets: [
        .executableTarget(
            name: "AnimeStream",
            path: "Sources/AnimeStream"
        )
    ]
)
