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
      .buttonStyle(.borderedProminent)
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
