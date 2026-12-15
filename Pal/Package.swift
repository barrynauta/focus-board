// swift-tools-version:5.10
import PackageDescription

// The Pal that steps in at the bottom right of the screen: the bear and the panda, their pictures and the
// panel they appear in. Used by Posture Pal and by Focus Board; each app copies Resources/ into its bundle.
let package = Package(
    name: "Pal",
    platforms: [.macOS(.v14)],
    products: [.library(name: "Pal", targets: ["Pal"])],
    targets: [.target(name: "Pal", path: "Sources/Pal")]
)
