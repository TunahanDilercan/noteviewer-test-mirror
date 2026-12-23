import Foundation
import Observation

/// Tells every window that a note was deleted, so none keeps showing it (or lets the user
/// write on it).
@Observable
@MainActor
final class DeletedNotes {
  struct Deletion: Equatable {
    let noteID: UUID
    /// The sample note keeps its id: deleting it twice is two deletions.
    let number: Int
  }

  private(set) var latest: Deletion?

  func announce(_ noteID: UUID) {
    latest = Deletion(noteID: noteID, number: (latest?.number ?? 0) + 1)
  }
}
