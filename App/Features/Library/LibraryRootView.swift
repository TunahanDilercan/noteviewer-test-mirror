import Core
import SwiftUI

/// Every window: the library once the persistent store is open. Until then a screen that
/// says the notes are kept and offers Try Again; nothing can be added meanwhile, so
/// nothing looks saved that is not (`LibraryOpener`). Files opened in the app are
/// queued for the library; share-extension deliveries wait in the App Group inbox.
struct LibraryRootView: View {
  let opener: LibraryOpener<AppDependencies>
  /// The note this window was opened for (Open in New Window).
  @Binding var windowNoteID: UUID?

  var body: some View {
    Group {
      switch opener.state {
      case .open(let dependencies):
        LibraryScreen(
          dependencies: dependencies, opener: opener, windowNoteID: $windowNoteID)
      case .opening:
        ProgressView {
          Text(.Library.storageOpening)
        }
        .accessibilityIdentifier("storage.opening")
      case .unavailable:
        LibraryUnavailableView {
          Task { await opener.tryOpening() }
        }
      }
    }
    .preferredColorScheme(UITestSupport.isDark ? .dark : nil)
    .onOpenURL { url in
      if url.isFileURL {
        opener.receive(file: url)
      } else if let link = SharedNoteLink(url) {
        NoteRequests.shared.waiting = .link(link)
      }
    }
    .task {
      if let url = UITestSupport.takeOpenedFile() { opener.receive(file: url) }
      await opener.receiveLeftovers { await FileLoader.leftovers() }
      await opener.tryOpening()
    }
  }
}

/// The library could not be opened. The notes on the device are not touched; Try Again
/// opens the same store again.
struct LibraryUnavailableView: View {
  let tryAgain: () -> Void

  var body: some View {
    ContentUnavailableView {
      Label {
        Text(.Library.storageUnavailableTitle)
      } icon: {
        Image(systemName: "exclamationmark.triangle")
      }
    } description: {
      Text(.Library.storageUnavailableMessage)
    } actions: {
      Button(action: tryAgain) {
        Text(.Library.storageTryAgain)
      }
      .mainActionStyle()
      .accessibilityIdentifier("storage.tryAgain")
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("storage.unavailable")
  }
}
