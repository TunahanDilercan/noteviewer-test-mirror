// swift-tools-version: 6.2
// ReaderKit: the sandboxed WKWebView reader (scheme handler, content rules, navigation
// policy, dialogs, per-note data stores). App target only; never the share extension.

import PackageDescription

let package = Package(
  name: "ReaderKit",
  platforms: [.iOS(.v26)],
  products: [
    .library(name: "ReaderKit", targets: ["ReaderKit"])
  ],
  dependencies: [
    .package(path: "../Core")
  ],
  targets: [
    .target(
      name: "ReaderKit", dependencies: ["Core"],
      // Copied as a folder: notes ask for these files by path (Core `OfflineLibrary`).
      resources: [.copy("OfflineLibraries")]),
    .testTarget(name: "ReaderKitTests", dependencies: ["ReaderKit"]),
  ],
  swiftLanguageModes: [.v6]
)
