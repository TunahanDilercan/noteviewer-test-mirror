import DesignSystem
import SwiftUI

/// The library before the first note: open one, or explore the sample.
struct EmptyLibraryView: View {
  let router: AppRouter
  let model: LibraryModel
  @Binding var isLinkHelpPresented: Bool

  var body: some View {
    ContentUnavailableView {
      Label {
        Text(.Library.emptyTitle)
      } icon: {
        Image(systemName: "doc.richtext")
          .accessibilityHidden(true)
      }
    } description: {
      Text(.Library.emptyMessage)
    } actions: {
      // Always stacked: side by side they only just fit the narrow iPad sidebar,
      // and the audit flags them as clipped at larger text sizes.
      // Main path first (open a note, or explore the sample); pasting code and the
      // AI prompt are second paths for people who copy code from an AI chat.
      VStack(spacing: Spacing.s) {
        Button {
          router.isFileImporterPresented = true
        } label: {
          Text(.Library.openFile)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("library.openNote")
        Button {
          Task { await model.importSample() }
        } label: {
          Text(.Library.trySample)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("library.trySample")
      }
      .controlSize(.large)
      VStack(spacing: Spacing.xxs) {
        secondaryButton(.Library.pasteHTML, id: "library.emptyPaste") {
          router.isPasteSheetPresented = true
        }
        secondaryButton(.Import.aiPromptTitle, id: "library.emptyAIPrompt") {
          router.isAIPromptSheetPresented = true
        }
        secondaryButton(.Library.linkHelp, id: "library.linkHelp") {
          isLinkHelpPresented = true
        }
      }
    }
  }

  private func secondaryButton(
    _ title: LocalizedStringResource, id: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Text(title)
        .frame(minHeight: Metrics.minTapTarget)
        .contentShape(.rect)
    }
    .accessibilityIdentifier(id)
  }
}
