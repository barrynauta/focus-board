// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "FocusBoard",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "FocusBoard", path: "Sources/FocusBoard")
    ]
)
