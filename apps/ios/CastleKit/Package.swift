// swift-tools-version: 6.0
// CastleKit: the platform-neutral sender core for the Castle iOS/iPadOS app.
// Foundation-only (plus CryptoKit and Network where the platform has them), so `swift test` runs on macOS CI.
import PackageDescription

let package = Package(
    name: "CastleKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CastleKit", targets: ["CastleKit"]),
    ],
    targets: [
        .target(name: "CastleKit"),
        .testTarget(name: "CastleKitTests", dependencies: ["CastleKit"]),
    ]
)
