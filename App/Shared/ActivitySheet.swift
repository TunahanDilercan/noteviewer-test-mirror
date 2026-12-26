import SwiftUI
import UIKit

/// A generated file waiting to be shared (e.g. an exported PDF).
struct ExportedFile: Identifiable {
  let id = UUID()
  let url: URL
}

/// The system share sheet for items produced on demand (`ShareLink` needs them up front).
/// On iPhone it opens half-way, as in other apps, so what is being shared stays in view.
struct ShareSheet: View {
  let items: [Any]

  var body: some View {
    ActivitySheet(items: items)
      .ignoresSafeArea(edges: .bottom)
      .presentationDetents([.medium, .large])
  }
}

private struct ActivitySheet: UIViewControllerRepresentable {
  let items: [Any]

  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: items, applicationActivities: nil)
  }

  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
