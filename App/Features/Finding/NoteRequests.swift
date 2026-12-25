import Foundation
import Observation

/// A note asked for outside the app: a tapped reminder, a search result, a shortcut. It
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
  }

  var waiting: Request?
}
