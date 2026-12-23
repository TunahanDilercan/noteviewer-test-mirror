import Foundation
import Observation

/// What happened to one file opened in the app (`LibraryOpener.importPendingFiles`).
public enum OpenedFileOutcome: Equatable, Sendable {
  /// It is a note in the library now.
  case saved
  /// It can never become a note (not HTML, too large, gone); its error was shown.
  case rejected
  /// Saving failed for now (storage); it stays first in the queue for the next pass.
  case retryLater
}

/// Opens the note library at launch, and never pretends to have one.
///
/// When the persistent store cannot be opened (a full or protected disk, a damaged
/// store), the app used to switch to a throwaway in-memory library: notes added there
/// looked saved and were gone after the next launch. Now the library is simply
/// unavailable until it opens: the screen says so and offers Try Again, and nothing can
/// be imported meanwhile.
/// - Files opened in the app are queued and imported by one pass at a time, oldest
///   first, only into the open library. A file leaves the queue only once it was saved
///   or rejected for good; after a temporary failure it waits (first) for the next pass.
/// - Share-extension deliveries stay in the App Group inbox, which is only processed by
///   an open library; each is imported once by its delivery id.
/// - Try Again while an attempt is running does nothing (no second store).
@MainActor
@Observable
public final class LibraryOpener<Library: AnyObject> {
  public enum State {
    case opening
    case open(Library)
    /// The last attempt failed; nothing was opened in its place.
    case unavailable
  }

  public private(set) var state: State = .opening
  /// Opened files not imported yet, oldest first.
  public private(set) var pendingFiles: [URL] = []
  /// Attempts made so far (shown nowhere; for tests and logs).
  public private(set) var attempts = 0

  @ObservationIgnored private let open: @MainActor () async throws -> Library
  @ObservationIgnored private var isAttempting = false
  @ObservationIgnored private var isImportingFiles = false

  public init(open: @escaping @MainActor () async throws -> Library) {
    self.open = open
  }

  public var library: Library? {
    if case .open(let library) = state { return library }
    return nil
  }

  /// Opens the library unless it is open or an attempt is running. Used at launch and
  /// by Try Again.
  public func tryOpening() async {
    guard library == nil, !isAttempting else { return }
    isAttempting = true
    defer { isAttempting = false }
    state = .opening
    attempts += 1
    do {
      state = .open(try await open())
    } catch {
      state = .unavailable
    }
  }

  /// A file the user opened in the app. Queued until it is imported.
  public func receive(file url: URL) {
    pendingFiles.append(url)
  }

  /// Imports the queued files one at a time, oldest first, with `importFile` (which
  /// shows any error). Saved and rejected files leave the queue; a temporary failure
  /// ends the pass with that file still first, so the order is kept and it is tried
  /// again by the next pass (a new file, the app becoming active). Files that arrive
  /// during a pass join it. Does nothing while the library is not open or a pass runs.
  public func importPendingFiles(using importFile: (URL) async -> OpenedFileOutcome) async {
    guard library != nil, !isImportingFiles else { return }
    isImportingFiles = true
    defer { isImportingFiles = false }
    while let url = pendingFiles.first {
      switch await importFile(url) {
      case .saved, .rejected:
        pendingFiles.removeFirst()
      case .retryLater:
        return
      }
    }
  }
}
