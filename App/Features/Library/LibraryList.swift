import Core
import Persistence
import SwiftUI

/// The notes, newest first, under headings that say when they were last opened.
struct LibraryList: View {
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
  @Environment(\.openWindow) private var openWindow
  @Bindable var router: AppRouter
  @Bindable var model: LibraryModel

  var body: some View {
    let sections = RecencyGroup.split(model.visibleNotes) { $0.recency }
    List(selection: $router.selectedNoteID) {
      // A row that scrolls: beside the list it hid the title above it. First, because on iPad
      // the tool picker floats over the lower edge.
      if model.hasWaitingShares, !sections.isEmpty {
        Section { WaitingSharesNotice(model: model).selectionDisabled() }
      }
      ForEach(sections) { section in
        Section {
          ForEach(section.items) { note in row(note) }
        } header: {
          // One heading over everything would say nothing.
          if sections.count > 1 { Text(section.group.title) }
        }
      }
    }
    .overlay {
      if model.isSearchingWithoutResults {
        ContentUnavailableView.search(text: model.searchText)
      } else if model.isFilteredEmpty {
        ContentUnavailableView {
          Label {
            Text(.Library.noResultsTitle)
          } icon: {
            Image(systemName: "line.3.horizontal.decrease.circle")
              .accessibilityHidden(true)
          }
        }
      }
    }
    .searchable(text: $model.searchText, prompt: Text(.Library.searchPrompt))
    .refreshable { await model.refresh() }
  }

  private func row(_ note: NoteSummary) -> some View {
    NoteRow(
      note: note, hasHandwriting: model.hasHandwriting(note),
      hasReminder: model.hasReminder(note), isSelected: router.selectedNoteID == note.id
    )
    .tag(note.id)
    // Not the destructive role: the row would slide away before the answer.
    .swipeActions(edge: .trailing) { deleteButton(note, role: nil).tint(.red) }
    .swipeActions(edge: .leading) { favoriteButton(note).tint(.yellow) }
    .contextMenu {
      if supportsMultipleWindows {
        OpenInNewWindowButton { openWindow(value: note.id) }
      }
      favoriteButton(note)
      RenameNoteButton { router.renamingNote = note }
      moveButton(note)
      deleteButton(note, role: .destructive)
    }
  }

  private func favoriteButton(_ note: NoteSummary) -> some View {
    FavoriteButton(isFavorite: note.isFavorite) { Task { await model.toggleFavorite(note) } }
  }

  private func moveButton(_ note: NoteSummary) -> some View {
    MoveToFolderButton { router.movingNote = note }
  }

  private func deleteButton(_ note: NoteSummary, role: ButtonRole?) -> some View {
    DeleteNoteButton(role: role) { router.deletingNote = note }
  }
}

extension RecencyGroup {
  var title: LocalizedStringResource {
    switch self {
    case .today: .Library.sectionToday
    case .previousWeek: .Library.sectionWeek
    case .earlier: .Library.sectionEarlier
    }
  }
}
