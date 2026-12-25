import Persistence
import SwiftUI

/// The questions asked about one note, from the library row and from the open note: a new
/// name, and whether to delete it.
struct NoteAlerts: ViewModifier {
  @Bindable var router: AppRouter
  let model: LibraryModel

  func body(content: Content) -> some View {
    content
      .deleteNoteAlert($router.deletingNote) { note in
        Task { await model.delete(note.id) }
      }
      .alert(
        Text(.Library.renameTitle), isPresented: isRenaming, presenting: router.renamingNote
      ) { note in
        TextField(text: $router.newTitle, prompt: Text(.Library.untitled)) {
          Text(.Library.renameTitle)
        }
        .accessibilityIdentifier("rename.title")
        Button {
          let title = router.newTitle
          Task { await model.rename(note, to: title) }
        } label: {
          Text(.Library.renameTitle)
        }
        Button(role: .cancel) {
        } label: {
          Text(.Import.cancelAction)
        }
      }
  }

  private var isRenaming: Binding<Bool> {
    Binding(
      get: { router.renamingNote != nil }, set: { if !$0 { router.renamingNote = nil } })
  }
}
