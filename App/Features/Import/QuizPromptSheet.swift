import Core
import DesignSystem
import Persistence
import SwiftUI

/// "Make a Quiz from This Note": the note's text with a prompt, for the user's own AI app.
/// The text is shown first and can be changed; nothing leaves the app until the user
/// copies or shares it. The reply comes back through the paste sheet as a note of its own.
struct QuizPromptSheet: View {
  @Environment(\.dismiss) private var dismiss
  @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 220
  @State private var text = ""
  @State private var isReading = true

  /// The note's render copy.
  let page: URL
  /// Called when the user wants to paste the AI's reply; the sheet then closes.
  let onPasteReply: () -> Void

  private static var paragraphs: [String] {
    let parts: [LocalizedStringResource] = [
      .Import.aiPrompt, .Import.aiPromptSaveAnswers, .Import.quizPromptFocus,
    ]
    return parts.map { String(localized: $0) }
  }

  var body: some View {
    PromptPage(title: .Import.quizTitle) {
      PromptSteps(paste: .Import.quizStep2)
      PromptText(paragraphs: Self.paragraphs)
      noteText
      PromptActions(prompt: Self.prompt(for: text)) {
        onPasteReply()
        dismiss()
      }
      .disabled(isReading || hasNoText)
    }
    .task {
      text = await Self.text(of: page)
      isReading = false
    }
  }

  /// A page that a script draws has none: a prompt without it would get an invented quiz.
  private var hasNoText: Bool { text.allSatisfy(\.isWhitespace) }

  private var hint: LocalizedStringResource {
    hasNoText && !isReading ? .Import.quizNoText : .Import.quizHint
  }

  private var noteText: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Text(.Import.quizTextHeading)
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      TextEditor(text: $text)
        .font(.body)
        .scrollContentBackground(.hidden)
        .frame(height: editorHeight)
        .padding(Spacing.xs)
        .background(
          Color(uiColor: .secondarySystemBackground),
          in: RoundedRectangle(cornerRadius: Radius.box)
        )
        .overlay { if isReading { ProgressView() } }
        .accessibilityLabel(Text(.Import.quizTextHeading))
        .accessibilityIdentifier("quiz.text")
      Text(hint)
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  /// The note stands between marks, so the AI can tell it from what it is asked to do. The
  /// same marks inside the note lose their bracket: its text cannot step out of them.
  static func prompt(for text: String) -> String {
    let note = text.replacing(/<(?=[\s\/]*note\b)/.ignoresCase(), with: "‹")
    return (paragraphs + ["<note>\n\(note)\n</note>"]).joined(separator: "\n\n")
  }

  @concurrent
  nonisolated static func text(of page: URL) async -> String {
    guard let html = try? String(contentsOf: page, encoding: .utf8) else { return "" }
    return ReadableText(html: html).text
  }
}

/// Presents the screen and, once it is gone, the paste sheet.
struct QuizPromptPresenter: ViewModifier {
  @Bindable var router: AppRouter
  let files: NoteFileStore

  func body(content: Content) -> some View {
    content.sheet(item: $router.quizNote, onDismiss: { router.aiPromptSheetDismissed() }) { note in
      QuizPromptSheet(page: files.renderURL(for: note.id)) {
        router.opensPasteAfterAIPrompt = true
      }
    }
  }
}
