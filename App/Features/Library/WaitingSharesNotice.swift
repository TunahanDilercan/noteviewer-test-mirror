import SwiftUI

/// Shared notes are waiting in the inbox (they could not be added yet). Says so plainly,
/// with no file names, paths or content, and offers Try Again. It needs no dismissing:
/// it is gone after an attempt that leaves nothing waiting.
struct WaitingSharesNotice: View {
  let model: LibraryModel

  var body: some View {
    VStack(alignment: .leading) {
      // Not a Label: in the iPad sidebar its title is cut at large text sizes.
      HStack(alignment: .firstTextBaseline) {
        Image(systemName: "tray.and.arrow.down")
          .accessibilityHidden(true)
        Text(.Library.waitingSharesTitle)
          .font(.headline)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(.Library.waitingSharesMessage)
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
      Button {
        Task { await model.retryWaitingShares() }
      } label: {
        Text(.Library.storageTryAgain)
      }
      .mainActionStyle()
      .disabled(model.isRetryingShares)
      .accessibilityIdentifier("library.waitingShares.tryAgain")
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("library.waitingShares")
  }
}

#Preview {
  WaitingSharesNotice(model: LibraryModel(dependencies: .inMemory(), router: AppRouter()))
}
