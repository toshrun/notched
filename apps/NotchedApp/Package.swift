// swift-tools-version: 6.0
import PackageDescription

// Notched: the one Mac app. `NotchFit` is the hand fit of the notch, set pixel by pixel in a window over it, as a
// module of the app; `NotchedApp` is the executable that runs it. Its own package, like Notched Measure, so the
// libraries carry no dependency only the app needs.
let package = Package(
  name: "NotchedApp",
  platforms: [.macOS(.v13)],
  dependencies: [.package(name: "notched", path: "../.."), .package(name: "Rigging", path: "../../vendor/Rigging")],
  targets: [
    .target(
      name: "NotchFit",
      dependencies: [
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedDesign", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
        .product(name: "Rigging", package: "Rigging"),
      ]),
    .executableTarget(name: "NotchedApp", dependencies: ["NotchFit"]),
    .testTarget(
      name: "NotchFitTests",
      dependencies: [
        "NotchFit",
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedDesign", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
        .product(name: "Rigging", package: "Rigging"),
      ]),
  ]
)
