import DesignSystem
import SwiftUI
import UIKit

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
      .accessibilityIdentifier("reader.crash.reload")
    }
    .readableContentWidth()
    .padding()
  }
}

/// Shown above a note that asks for online content, which the reader does not load.
/// Its AI can put everything into the file; the button copies what to ask for.
struct ReaderOnlineNotice: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var didCopy = false

  var body: some View {
    layout {
      notice
        .frame(maxWidth: .infinity, alignment: .leading)
      copyButton
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, Spacing.m)
    .padding(.vertical, Spacing.xs)
    // Not the see-through bar: a dark note under it would make the text hard to read.
    .background(Color(uiColor: .secondarySystemBackground), ignoresSafeAreaEdges: .all)
  }

  /// Side by side on a wide screen. The same two views in both, so a new text size changes
  /// them in place.
  private var layout: AnyLayout {
    sizeClass == .regular && !typeSize.isAccessibilitySize
      ? AnyLayout(HStackLayout(spacing: Spacing.m))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
  }

  private var notice: some View {
    Label {
      Text(.Reader.onlineContentNotice)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "wifi.slash")
        .accessibilityHidden(true)
    }
    .font(.footnote)
    .accessibilityIdentifier("reader.onlineNotice")
  }

  private var copyTitle: LocalizedStringResource {
    didCopy ? .Import.aiPromptCopied : .Errors.copyPromptAction
  }

  private var copyButton: some View {
    Button {
      UIPasteboard.general.string = String(localized: .Reader.onlineFixPrompt)
      didCopy = true
      AccessibilityNotification.Announcement(String(localized: .Import.aiPromptCopied)).post()
    } label: {
      Label {
        Text(copyTitle)
          .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
      }
      .font(.footnote.weight(.semibold))
      .frame(minHeight: Metrics.minTapTarget)
      .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .accessibilityIdentifier("reader.copyFixPrompt")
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
