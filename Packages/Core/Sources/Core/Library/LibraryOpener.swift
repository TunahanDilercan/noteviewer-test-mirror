import Foundation
import Observation

/// What happened to one file opened in the app (`LibraryOpener.importPendingFiles`).
public enum OpenedFileOutcome: Equatable, Sendable {
  /// It is a note in the library now.
  case saved
  /// It can never become a note (not HTML, too large, gone); its error was shown.
  case rejected
  /// Saving failed for now (storage). It waits for the next pass, and so do the others.
  case retryLater
  /// This file could not be read for now; its error was shown. The others go on.
  case unreadable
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
///   or rejected for good; after a temporary failure it waits for the next pass. No file
///   keeps the others waiting for ever: one that cannot be read is passed over and given
///   up after `OpenedFileSource.maxReads` tries, and one that cannot be stored twice (too
///   big for the space left) goes to the end.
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
  public var pendingFiles: [URL] { queue.map(\.url) }
  /// Counts the files that arrived. Watch this, not `pendingFiles`: a file leaving the
  /// queue must not start another pass.
  public private(set) var arrivals = 0
  /// Attempts made so far (shown nowhere; for tests and logs).
  public private(set) var attempts = 0

  private struct OpenedFile {
    let url: URL
    var failedReads = 0
    var failedSaves = 0
  }

  private var queue: [OpenedFile] = []
  /// Left by an earlier run and taken in at launch (`receiveLeftovers`).
  @ObservationIgnored private var leftovers: Set<URL> = []
  @ObservationIgnored private var hasLookedForLeftovers = false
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
    // The file that launched the app already lies in the inbox when it is announced, so
    // it can have been taken for a leftover. It is the same file while it waits or is
    // gone; a new one with that name is there again.
    if leftovers.remove(url.standardizedFileURL) != nil, isWaiting(url) || !exists(url) {
      return
    }
    queue.append(OpenedFile(url: url))
    arrivals += 1
  }

  /// Takes in what an earlier run did not finish, once per launch. Call it before the
  /// library opens: nothing is imported, and so nothing removed, meanwhile.
  public func receiveLeftovers(_ find: () async -> [URL]) async {
    guard !hasLookedForLeftovers else { return }
    hasLookedForLeftovers = true
    for url in await find() where !isWaiting(url) && exists(url) {
      leftovers.insert(url.standardizedFileURL)
      queue.append(OpenedFile(url: url))
      arrivals += 1
    }
  }

  private func isWaiting(_ url: URL) -> Bool {
    queue.contains { $0.url.standardizedFileURL == url.standardizedFileURL }
  }

  private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  /// Imports the queued files one at a time, oldest first, with `importFile` (which
  /// shows any error, and learns whether this is the file's last try). Saved and rejected
  /// files leave the queue. A file that cannot be read waits, the next one goes on. A
  /// storage failure ends the pass. What waits is tried again by the next pass (a new
  /// file, the app becoming active). Files that arrive during a pass join it. Does
  /// nothing while the library is not open or a pass runs.
  public func importPendingFiles(
    using importFile: (URL, _ isLastTry: Bool) async -> OpenedFileOutcome
  ) async {
    guard library != nil, !isImportingFiles else { return }
    isImportingFiles = true
    defer { isImportingFiles = false }
    var index = 0
    // Only this pass removes files; new ones are added at the end.
    while index < queue.count {
      let isLastTry = queue[index].failedReads + 1 >= OpenedFileSource.maxReads
      switch await importFile(queue[index].url, isLastTry) {
      case .saved, .rejected:
        queue.remove(at: index)
      case .unreadable where isLastTry:
        queue.remove(at: index)
      case .unreadable:
        queue[index].failedReads += 1
        index += 1
      case .retryLater:
        queue[index].failedSaves += 1
        if queue[index].failedSaves > 1 { queue.append(queue.remove(at: index)) }
        return
      }
    }
  }
}
