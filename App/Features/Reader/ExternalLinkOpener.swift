import SwiftUI
import UIKit

/// Hands a confirmed outside link to the system (browser, Mail, Phone). The reader calls
/// this only after the user chose Open in the "Open this link?" question.
@MainActor
enum ExternalLinkOpener {
  static func open(_ url: URL) {
    if UITestSupport.recordsOpenedLinks {
      OpenedLinks.shared.urls.append(url)
    } else {
      UIApplication.shared.open(url)
    }
  }
}

/// UI tests only (`-UITestRecordOpenedLinks`): links handed to the system are recorded
/// instead of leaving the app, so a test can count the open calls.
@Observable
@MainActor
final class OpenedLinks {
  static let shared = OpenedLinks()
  var urls: [URL] = []
}

/// UI tests only: the recorded open calls as an accessibility value. Never shown to users.
struct OpenedLinksProbe: View {
  var body: some View {
    Color.clear
      .allowsHitTesting(false)
      .accessibilityElement()
      .accessibilityIdentifier("reader.openedLinks")
      .accessibilityValue(
        Text(verbatim: OpenedLinks.shared.urls.map(\.absoluteString).joined(separator: " ")))
  }
}
