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
      Text(.Reader.openLinkMessage(url.host() ?? url.absoluteString))
    }
  }
}
