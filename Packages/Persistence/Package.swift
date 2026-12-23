// swift-tools-version: 6.2
// Persistence: SwiftData models, file store, App Group inbox. Shared by the app and the
// share extension, so it must stay light (no WebKit, no SwiftUI views). docs/13 §2.

import PackageDescription

let package = Package(
  name: "Persistence",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "Persistence", targets: ["Persistence"])
  ],
  dependencies: [
    .package(path: "../Core")
  ],
  targets: [
    .target(name: "Persistence", dependencies: ["Core"]),
    .testTarget(name: "PersistenceTests", dependencies: ["Persistence", "Core"]),
  ],
  swiftLanguageModes: [.v6]
)
