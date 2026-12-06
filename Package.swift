// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BlockHost",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "BlockHost",
            path: "Sources/BlockHost"
        )
    ]
)
