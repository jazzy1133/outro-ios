// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "OutroSpike",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // An xtool project should contain exactly one library product,
        // representing the main app.
        .library(
            name: "OutroSpike",
            targets: ["OutroSpike"]
        ),
    ],
    targets: [
        .target(
            name: "OutroSpike"
        ),
    ]
)
