import DesignSystem
import Persistence
import SwiftUI

/// Beside the library on wide windows while no note is open: the note opened last, one
/// tap away, and the ways to add another. Replaces an empty "nothing selected" area.
struct LibraryStartView: View {
  let router: AppRouter
  let model: LibraryModel
  @Binding var isLinkHelpPresented: Bool

  var body: some View {
    if model.notes.isEmpty {
      EmptyLibraryView(router: router, model: model, isLinkHelpPresented: $isLinkHelpPresented)
    } else {
      VStack(spacing: Spacing.xxl) {
        if let note = model.lastOpenedNote {
          VStack(alignment: .leading, spacing: Spacing.s) {
            heading(.Library.continueTitle)
            ContinueCard(note: note, hasHandwriting: model.hasHandwriting(note)) {
              router.selectedNoteID = note.id
            }
          }
        }
        VStack(alignment: .leading, spacing: Spacing.m) {
          heading(.Library.startTitle)
          AddNoteButtons(router: router, model: model) {}
            .frame(maxWidth: .infinity)
        }
      }
      .padding(Spacing.xl)
      .readableContentWidth()
    }
  }

  private func heading(_ title: LocalizedStringResource) -> some View {
    Text(title)
      .font(.title2.bold())
      .accessibilityAddTraits(.isHeader)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The note opened last, as one big button.
private struct ContinueCard: View {
  let note: NoteSummary
  let hasHandwriting: Bool
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(spacing: Spacing.m) {
        NoteRow(note: note, hasHandwriting: hasHandwriting)
          .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.forward")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .padding(Spacing.m)
      .background(.background.secondary, in: .rect(cornerRadius: Radius.card))
      .contentShape(.rect(cornerRadius: Radius.card))
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("library.continue")
  }
}
