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
      AddNoteButtons(router: router, model: model) {
        HelpButton { isLinkHelpPresented = true }
      }
    }
  }
}

/// The ways to add a note as buttons. Always stacked: side by side they only just fit a
/// narrow iPad column, and the audit flags them as clipped at larger text sizes.
/// Main path first (open a note, or explore the sample); pasting code and the AI prompt
/// are second paths for people who copy code from an AI chat.
struct AddNoteButtons<Footer: View>: View {
  let router: AppRouter
  let model: LibraryModel
  @ViewBuilder let footer: Footer

  var body: some View {
    VStack(spacing: Spacing.m) {
      VStack(spacing: Spacing.s) {
        Button {
          router.isFileImporterPresented = true
        } label: {
          mainLabel(.Library.openFile)
        }
        .mainActionStyle()
        .accessibilityIdentifier("library.openNote")
        Button {
          Task { await model.importSample() }
        } label: {
          mainLabel(.Library.trySample)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("library.trySample")
      }
      .controlSize(.large)
      .frame(maxWidth: Metrics.actionWidth)
      VStack(spacing: Spacing.xxs) {
        TextActionButton(title: .Library.pasteHTML, identifier: "library.emptyPaste") {
          router.isPasteSheetPresented = true
        }
        TextActionButton(title: .Import.aiPromptTitle, identifier: "library.emptyAIPrompt") {
          router.isAIPromptSheetPresented = true
        }
        footer
      }
    }
  }

  private func mainLabel(_ title: LocalizedStringResource) -> some View {
    Text(title)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity)
  }
}

struct HelpButton: View {
  let action: () -> Void

  var body: some View {
    TextActionButton(title: .Library.linkHelp, identifier: "library.linkHelp", action: action)
  }
}

/// A second-level action: text only, with a full-size touch area.
private struct TextActionButton: View {
  let title: LocalizedStringResource
  let identifier: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(title)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: Metrics.minTapTarget)
        .contentShape(.rect)
    }
    .accessibilityIdentifier(identifier)
  }
}
