import DesignSystem
import SwiftUI

/// The page's process ended (usually out of memory); the note itself is fine.
struct ReaderCrashCard: View {
  let reload: () -> Void

  var body: some View {
    InlineMessage(
      systemImage: "arrow.clockwise.circle",
      title: Text(.Reader.crashedTitle),
      message: Text(.Reader.crashedMessage)
    ) {
      Button(action: reload) {
        Text(.Reader.reload)
      }
      .mainActionStyle()
    }
    .readableContentWidth()
    .padding()
  }
}

/// Shown above a note that asks for online content, which the reader does not load.
struct ReaderOnlineNotice: View {
  var body: some View {
    Label {
      Text(.Reader.onlineContentNotice)
        .font(.footnote)
    } icon: {
      Image(systemName: "wifi.slash")
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, Spacing.m)
    .padding(.vertical, Spacing.xs)
    .background(.bar)
  }
}

/// The page did not load. Reload rebuilds the copy it is shown from; the original is safe.
struct ReaderLoadFailedCard: View {
  let isRepairing: Bool
  let reload: () -> Void

  var body: some View {
    InlineMessage(
      systemImage: "exclamationmark.triangle",
      title: Text(.Reader.loadFailedTitle),
      message: Text(.Reader.loadFailedMessage)
    ) {
      Button(action: reload) {
        if isRepairing {
          ProgressView()
        } else {
          Text(.Reader.reload)
        }
      }
      .mainActionStyle()
      .disabled(isRepairing)
      .accessibilityIdentifier("reader.reload")
    }
    .readableContentWidth()
    .padding()
    .accessibilityIdentifier("reader.loadFailed")
  }
}
