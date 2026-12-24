// swift-tools-version: 6.0
import PackageDescription

// The Rigging design library's Notched values, vendored once for NotchFit and Notched Measure. SwiftUI, so macOS only.
let package = Package(
  name: "Rigging",
  platforms: [.macOS(.v13)],
  products: [.library(name: "Rigging", targets: ["Rigging"])],
  targets: [.target(name: "Rigging")]
)
