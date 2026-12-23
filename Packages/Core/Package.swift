// swift-tools-version: 6.2
// Core: pure Foundation logic. Must build and test on Windows/Linux/macOS (docs/13 §1).
// Never import UIKit, SwiftUI, WebKit or SwiftData here. No user-facing strings.

import PackageDescription

let package = Package(
  name: "Core",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "Core", targets: ["Core"])
  ],
  targets: [
    .target(name: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
  ],
  swiftLanguageModes: [.v6]
)
