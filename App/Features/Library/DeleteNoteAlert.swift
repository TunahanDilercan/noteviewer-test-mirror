import Persistence
import SwiftUI

extension View {
  /// Asks before a note is deleted: there is no trash to bring it back from, and the
  /// handwriting and quiz answers go with it.
  func deleteNoteAlert(
    _ note: Binding<NoteSummary?>, delete: @escaping (NoteSummary) -> Void
  ) -> some View {
    modifier(DeleteNoteAlert(note: note, delete: delete))
  }
}

private struct DeleteNoteAlert: ViewModifier {
  @Binding var note: NoteSummary?
  let delete: (NoteSummary) -> Void

  /// Names the note, so a slip on the wrong row is noticed.
  private func title(_ note: NoteSummary) -> Text {
    let name = note.title.isEmpty ? String(localized: .Library.untitled) : note.title
    return Text(.Library.deleteConfirmTitle(name))
  }

  func body(content: Content) -> some View {
    content.alert(
      note.map { title($0) } ?? Text(verbatim: ""),
      isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } }),
      presenting: note
    ) { note in
      Button(role: .destructive) {
        delete(note)
      } label: {
        Text(.Library.delete)
      }
      Button(role: .cancel) {
      } label: {
        Text(.Import.cancelAction)
      }
    } message: { _ in
      Text(.Library.deleteConfirmMessage)
    }
  }
}
