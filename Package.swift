// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Nyativity",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Nyativity", path: "Sources/Nyativity")
    ]
)
