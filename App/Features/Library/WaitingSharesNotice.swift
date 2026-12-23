import SwiftUI

/// Shared notes are waiting in the inbox (they could not be added yet). Says so plainly,
/// with no file names, paths or content, and offers Try Again. It needs no dismissing:
/// it is gone after an attempt that leaves nothing waiting.
struct WaitingSharesNotice: View {
  let isRetrying: Bool
  let retry: () -> Void

  var body: some View {
    VStack(alignment: .leading) {
      Label {
        Text(.Library.waitingSharesTitle)
          .font(.headline)
      } icon: {
        Image(systemName: "tray.and.arrow.down")
          .accessibilityHidden(true)
      }
      Text(.Library.waitingSharesMessage)
        .font(.subheadline)
        .foregroundStyle(.secondary)
      Button(action: retry) {
        Text(.Library.storageTryAgain)
      }
      .buttonStyle(.bordered)
      .disabled(isRetrying)
      .accessibilityIdentifier("library.waitingShares.tryAgain")
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .background(.regularMaterial)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("library.waitingShares")
  }
}

#Preview {
  WaitingSharesNotice(isRetrying: false) {}
}
