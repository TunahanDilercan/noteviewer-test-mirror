import Foundation
import Observation

/// Tells every window that notes were deleted or got something back from a backup, so none
/// keeps showing what is no longer true (or lets the user write on it).
@Observable
@MainActor
final class NoteSignal {
  struct Signal: Equatable {
    let noteIDs: Set<UUID>
    /// The sample note keeps its id: deleting it twice is two signals.
    let number: Int
  }

  private(set) var latest: Signal?

  func announce(_ noteIDs: Set<UUID>) {
    latest = Signal(noteIDs: noteIDs, number: (latest?.number ?? 0) + 1)
  }
}
