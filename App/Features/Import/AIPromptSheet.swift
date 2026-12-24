import Core
import DesignSystem
import SwiftUI
import UIKit

/// Free "Make a Note with AI" guide. Shows the shared AI prompt so the user can read,
/// copy or share it to an AI app of their choice, then continue to the paste sheet with
/// the reply. The app itself makes no AI request and never sends the user's notes.
struct AIPromptSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var didCopy = false
  @AppStorage(StudyGoal.storageKey) private var goal = StudyGoal.classes

  /// Called when the user wants to paste the AI's reply; the sheet then closes.
  let onPasteReply: () -> Void

  /// The shared prompt, then one sentence that fits what the notes are for. A new
  /// paragraph, not a space: not every language puts a space between sentences.
  private var prompt: String {
    promptParagraphs.joined(separator: "\n\n")
  }

  private var promptParagraphs: [String] {
    [String(localized: .Import.aiPrompt), String(localized: goal.promptFocus)]
  }

  private var copyTitle: LocalizedStringResource {
    didCopy ? .Import.aiPromptCopied : .Import.aiPromptCopy
  }

  var body: some View {
    NavigationStack {
      // A plain scroll view (not a lazy Form): every part exists at every text size, so
      // it can be reached by scrolling and by VoiceOver, and all text scales fully.
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xl) {
          steps
          goalPicker
          promptBox
          actions
        }
        .padding(Spacing.l)
        .readableContentWidth()
      }
      .navigationTitle(Text(.Import.aiPromptTitle))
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

  private var steps: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      step(.Import.aiPromptStep1, symbol: "1.circle")
      step(.Import.aiPromptStep2, symbol: "2.circle")
      step(.Import.aiPromptStep3, symbol: "3.circle")
      Text(.Import.aiPromptPrivacy)
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var goalPicker: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(.Welcome.goalTitle)
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      Picker(selection: $goal) {
        ForEach(StudyGoal.allCases, id: \.self) { Text($0.title).tag($0) }
      } label: {
        Text(.Welcome.goalTitle)
      }
      .pickerStyle(.menu)
      .buttonStyle(.bordered)
      .accessibilityIdentifier("aiPrompt.goal")
      .onChange(of: goal) { didCopy = false }
    }
  }

  private var promptBox: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Text(.Import.aiPromptHeading)
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      // One text per paragraph: VoiceOver reads them one by one, and the accessibility
      // audit reports a text with an empty line inside as clipped. Not selectable: a long
      // press would copy half of the prompt, the button below copies all of it.
      VStack(alignment: .leading, spacing: Spacing.m) {
        ForEach(Array(promptParagraphs.enumerated()), id: \.offset) { index, paragraph in
          Text(verbatim: paragraph)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(index == 0 ? "aiPrompt.text" : "aiPrompt.focus")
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

  private var actions: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      Button {
        copyPrompt()
      } label: {
        actionLabel(copyTitle, symbol: didCopy ? "checkmark" : "doc.on.doc")
      }
      .mainActionStyle()
      .accessibilityIdentifier("aiPrompt.copy")

      ShareLink(item: prompt) {
        actionLabel(.Import.aiPromptShare, symbol: "square.and.arrow.up")
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("aiPrompt.share")

      Button {
        onPasteReply()
        dismiss()
      } label: {
        actionLabel(.Import.aiPromptPasteReply, symbol: "doc.on.clipboard")
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("aiPrompt.pasteReply")
    }
  }

  private func actionLabel(_ title: LocalizedStringResource, symbol: String) -> some View {
    Label {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: symbol)
    }
    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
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

  /// Copies only on an explicit tap; VoiceOver hears the confirmation.
  private func copyPrompt() {
    UIPasteboard.general.string = prompt
    didCopy = true
    AccessibilityNotification.Announcement(String(localized: .Import.aiPromptCopied)).post()
  }
}

#Preview {
  AIPromptSheet {}
}
