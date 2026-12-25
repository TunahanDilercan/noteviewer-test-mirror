import DesignSystem
import SwiftUI
import UIKit

/// The parts shared by the screens that hand a prompt to the user's own AI app
/// (`AIPromptSheet`, `QuizPromptSheet`). The app makes no AI request itself.
struct PromptSteps: View {
  /// Step 2: what to paste into the AI app.
  let paste: LocalizedStringResource

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      step(.Import.aiPromptStep1, symbol: "1.circle")
      step(paste, symbol: "2.circle")
      step(.Import.aiPromptStep3, symbol: "3.circle")
      Text(.Import.aiPromptPrivacy)
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func step(_ text: LocalizedStringResource, symbol: String) -> some View {
    Label {
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: symbol)
        .foregroundStyle(.tint)
    }
    .font(.body)
  }
}

/// The prompt to read before it goes anywhere.
struct PromptText: View {
  private static let names = ["aiPrompt.text", "aiPrompt.focus", "aiPrompt.more"]

  let paragraphs: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Text(.Import.aiPromptHeading)
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      // One text per paragraph: VoiceOver reads them one by one, and the accessibility
      // audit reports a text with an empty line inside as clipped. Not selectable: a long
      // press would copy half of the prompt, the button below copies all of it.
      VStack(alignment: .leading, spacing: Spacing.m) {
        ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
          Text(verbatim: paragraph)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(Self.names[min(index, 2)])
        }
      }
      .font(.body)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Spacing.m)
      .background(
        Color(uiColor: .secondarySystemBackground),
        in: RoundedRectangle(cornerRadius: Radius.box)
      )
    }
  }
}

/// Copy, share and paste the reply.
struct PromptActions: View {
  let prompt: String
  let onPasteReply: () -> Void
  /// What was copied; another prompt than that needs copying again.
  @State private var copied: String?

  private var isCopied: Bool { copied == prompt }

  private var copyTitle: LocalizedStringResource {
    isCopied ? .Import.aiPromptCopied : .Import.aiPromptCopy
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      Button {
        copyPrompt()
      } label: {
        label(copyTitle, symbol: isCopied ? "checkmark" : "doc.on.doc")
      }
      .mainActionStyle()
      .accessibilityIdentifier("aiPrompt.copy")

      ShareLink(item: prompt) {
        label(.Import.aiPromptShare, symbol: "square.and.arrow.up")
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("aiPrompt.share")

      Button {
        onPasteReply()
      } label: {
        label(.Import.aiPromptPasteReply, symbol: "doc.on.clipboard")
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("aiPrompt.pasteReply")
    }
  }

  private func label(_ title: LocalizedStringResource, symbol: String) -> some View {
    Label {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: symbol)
    }
    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
  }

  /// Copies only on an explicit tap; VoiceOver hears the confirmation.
  private func copyPrompt() {
    UIPasteboard.general.string = prompt
    copied = prompt
    AccessibilityNotification.Announcement(String(localized: .Import.aiPromptCopied)).post()
  }
}

/// The navigation bar and the scrolling column around the parts.
struct PromptPage<Content: View>: View {
  @Environment(\.dismiss) private var dismiss
  let title: LocalizedStringResource
  @ViewBuilder let content: Content

  var body: some View {
    NavigationStack {
      // A plain scroll view (not a lazy Form): every part exists at every text size, so
      // it can be reached by scrolling and by VoiceOver, and all text scales fully.
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xl) { content }
          .padding(Spacing.l)
          .readableContentWidth()
      }
      .navigationTitle(Text(title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .cancel) {
            dismiss()
          } label: {
            Label {
              Text(.Import.cancelAction)
            } icon: {
              Image(systemName: "xmark")
            }
            .labelStyle(.iconOnly)
          }
          .accessibilityIdentifier("aiPrompt.close")
        }
      }
    }
  }
}
