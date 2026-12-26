import DesignSystem
import SwiftUI

/// Over the library while a note comes in from a link.
struct ReceivingNoteView: View {
  var body: some View {
    ProgressView {
      Text(.Library.storageOpening)
    }
    .padding(Spacing.l)
    .background(.regularMaterial, in: .rect(cornerRadius: Radius.card))
    .accessibilityIdentifier("library.receiving")
  }
}
