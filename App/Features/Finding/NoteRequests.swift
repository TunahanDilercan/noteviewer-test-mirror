import Core
import Foundation
import Observation

/// A note asked for outside the app: a tapped reminder or link, a search result, a shortcut. It
/// waits here until a library opens it; what launched the app comes before the library is
/// open.
@Observable
@MainActor
final class NoteRequests {
  static let shared = NoteRequests()

  enum Request: Equatable {
    case note(UUID)
    /// The one the user had open last.
    case last
    /// The one behind a link; it may have to be fetched first.
    case link(SharedNoteLink)
  }

  var waiting: Request?
}
