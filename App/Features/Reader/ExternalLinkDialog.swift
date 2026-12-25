import SwiftUI

extension View {
  /// Asks before a link in a note leaves the app; the address is set by the note's page.
  func externalLinkDialog(_ link: Binding<URL?>) -> some View {
    confirmationDialog(
      Text(.Reader.openLinkTitle),
      isPresented: Binding(
        get: { link.wrappedValue != nil }, set: { if !$0 { link.wrappedValue = nil } }),
      titleVisibility: .visible,
      presenting: link.wrappedValue
    ) { url in
      Button {
        ExternalLinkOpener.open(url)
      } label: {
        Text(.Reader.openAction)
      }
      Button(role: .cancel) {
      } label: {
        Text(.Reader.cancel)
      }
    } message: { url in
      Text(verbatim: ExternalLinkText.message(for: url))
    }
  }
}

/// What the question says. The page makes the whole address, so it can carry what the user
/// typed into it (`?answers=…`): the address is shown, not only the site it goes to.
enum ExternalLinkText {
  private static let limit = 300

  static func message(for url: URL) -> String {
    let address = url.absoluteString
    guard let host = url.host() else {
      return String(localized: .Reader.openLinkMessage(shortened(address)))
    }
    let message = String(localized: .Reader.openLinkMessage(host))
    let isPlain =
      (url.path().isEmpty || url.path() == "/") && !address.contains { "?#@".contains($0) }
    return isPlain ? message : "\(message)\n\n\(shortened(address))"
  }

  /// A long address loses its middle; the "…" says so.
  static func shortened(_ address: String) -> String {
    guard address.count > limit else { return address }
    return "\(address.prefix(limit * 2 / 3))…\(address.suffix(limit / 3))"
  }
}
