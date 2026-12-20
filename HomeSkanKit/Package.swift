// swift-tools-version:5.9
import PackageDescription

// HomeSkanKit: everything HomeSkan does that does not need a camera. Room files, the library and its groups,
// reading a room (outline, area, walls, openings, furniture) and the STL export. Foundation only, so
// `swift test` runs on a Mac or on Linux without an iPhone.
let package = Package(
    name: "HomeSkanKit",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "HomeSkanKit", targets: ["HomeSkanKit"])
    ],
    targets: [
        .target(name: "HomeSkanKit"),
        .testTarget(
            name: "HomeSkanKitTests",
            dependencies: ["HomeSkanKit"],
            resources: [.copy("Fixtures")]
        )
    ]
)
