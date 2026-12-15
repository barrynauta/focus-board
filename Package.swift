// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "FocusBoard",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../shared/Pal")],
    targets: [
        .executableTarget(name: "FocusBoard", dependencies: [.product(name: "Pal", package: "Pal")], path: "Sources/FocusBoard")
    ]
)
