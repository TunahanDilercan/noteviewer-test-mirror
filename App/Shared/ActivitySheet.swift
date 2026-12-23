import SwiftUI
import UIKit

/// A generated file waiting to be shared (e.g. an exported PDF).
struct ExportedFile: Identifiable {
  let id = UUID()
  let url: URL
}

/// The system share sheet for items produced on demand (`ShareLink` needs them up front).
struct ActivitySheet: UIViewControllerRepresentable {
  let items: [Any]

  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: items, applicationActivities: nil)
  }

  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
