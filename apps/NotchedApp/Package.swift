// swift-tools-version: 6.0
import PackageDescription

// Notched: the one Mac app. `NotchFit` is the hand fit of the notch, set pixel by pixel in a window over it, and
// `NotchedMeasure` the observer's session, report and inspector, each a module of the app; `NotchedApp` is the
// executable: the home screen that names this Mac and runs them. Its own package, so the libraries carry no dependency
// only the app needs. Measure draws with the fit's card parts, so it depends on `NotchFit`. Measure needs macOS 15, so
// the app does.
let package = Package(
  name: "NotchedApp",
  platforms: [.macOS(.v15)],
  dependencies: [.package(name: "notched", path: "../.."), .package(name: "Rigging", path: "../../vendor/Rigging")],
  targets: [
    .target(
      name: "NotchFit",
      dependencies: [
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedDesign", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchedOutline", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
        .product(name: "Rigging", package: "Rigging"),
      ]),
    .target(
      name: "NotchedMeasure",
      dependencies: [
        "NotchFit",
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedDesign", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
        .product(name: "Rigging", package: "Rigging"),
      ]),
    .executableTarget(
      name: "NotchedApp",
      dependencies: [
        "NotchFit",
        "NotchedMeasure",
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchedProfiles", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
        .product(name: "Rigging", package: "Rigging"),
      ]),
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
    .testTarget(
      name: "NotchedMeasureTests",
      dependencies: [
        "NotchedMeasure",
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedDesign", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
        .product(name: "Rigging", package: "Rigging"),
      ],
      exclude: ["Fixtures"]),
    .testTarget(
      name: "NotchedAppTests",
      dependencies: [
        "NotchedApp",
        "NotchFit",
        "NotchedMeasure",
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchedProfiles", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
        .product(name: "Rigging", package: "Rigging"),
      ]),
  ]
)
