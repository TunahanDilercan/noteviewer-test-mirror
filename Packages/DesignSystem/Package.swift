// swift-tools-version: 6.2
// DesignSystem: tokens and shared SwiftUI components. Contains NO user-facing strings;
// callers pass LocalizedStringResource values in (docs/13 §1, §4).

import PackageDescription

let package = Package(
  name: "DesignSystem",
  platforms: [.iOS(.v26)],
  products: [
    .library(name: "DesignSystem", targets: ["DesignSystem"])
  ],
  targets: [
    .target(name: "DesignSystem"),
    .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"]),
  ],
  swiftLanguageModes: [.v6]
)
