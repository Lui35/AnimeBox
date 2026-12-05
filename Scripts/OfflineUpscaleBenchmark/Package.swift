// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "OfflineUpscaleBenchmark",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "Anime4KMetal", path: "../../ThirdParty/anime4k-metal")],
    targets: [
        .executableTarget(
            name: "OfflineUpscaleBenchmark",
            dependencies: [.product(name: "Anime4KMetal", package: "Anime4KMetal")]
        )
    ]
)
