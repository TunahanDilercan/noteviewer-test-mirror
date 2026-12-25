import Core
import DesignSystem
import SwiftUI

/// Free "Make a Note with AI" guide. Shows the shared AI prompt so the user can read,
/// copy or share it to an AI app of their choice, then continue to the paste sheet with
/// the reply. The app itself makes no AI request and never sends the user's notes.
struct AIPromptSheet: View {
  @Environment(\.dismiss) private var dismiss
  @AppStorage(StudyGoal.storageKey) private var goal = StudyGoal.classes

  /// Called when the user wants to paste the AI's reply; the sheet then closes.
  let onPasteReply: () -> Void

  /// The shared prompt, then one sentence that fits what the notes are for. A new
  /// paragraph, not a space: not every language puts a space between sentences.
  private var paragraphs: [String] {
    var parts: [LocalizedStringResource] = [.Import.aiPrompt, goal.promptFocus]
    // Notes for work have no quiz.
    if goal != .work { parts.append(.Import.aiPromptSaveAnswers) }
    return parts.map { String(localized: $0) }
  }

  var body: some View {
    PromptPage(title: .Import.aiPromptTitle) {
      PromptSteps(paste: .Import.aiPromptStep2)
      goalPicker
      PromptText(paragraphs: paragraphs)
      PromptActions(prompt: paragraphs.joined(separator: "\n\n")) {
        onPasteReply()
        dismiss()
      }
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
    }
  }
}

#Preview {
  AIPromptSheet {}
}
