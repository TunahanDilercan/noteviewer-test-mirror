import Core
import Foundation

public enum BackupError: Error, Equatable, Sendable {
  /// Not a backup of this app, damaged, or made by a newer version.
  case unreadable
}

public struct BackupResult: Equatable, Sendable {
  public var saved = 0
  /// Notes whose files could not be read; they are not in the backup.
  public var failed = 0
  /// Notes that are in the backup, but whose saved quiz answers could not be read.
  public var withoutAnswers = 0
  /// Notes that are in the backup, but whose handwriting is damaged.
  public var withoutInk = 0
}

public struct RestoreResult: Equatable, Sendable {
  public var added: [NoteSummary] = []
  /// Notes that were here, but without their handwriting or their page, and got it back.
  public var completed: Set<UUID> = []
  /// Notes that were here already; nothing about them was changed.
  public var kept = 0
  public var failed = 0
  /// Notes that are here now, but whose saved quiz answers did not come back.
  public var withoutAnswers = 0
  /// Notes that are here now, but whose handwriting in the backup is damaged.
  public var withoutInk = 0

  public init() {}
}

/// All notes in one file, and back: the notes as they were received, handwriting, folders,
/// favorites and saved answers. Restoring only adds what is missing. A note that is on the
/// device keeps its own state, so the same backup can be restored twice.
public struct LibraryBackup: Sendable {
  /// Saved quiz answers live in WebKit, which only the app has.
  public typealias ReadAnswers = @Sendable (UUID) async throws -> Data?
  public typealias WriteAnswers = @Sendable (UUID, Data) async throws -> Void

  let repository: any NoteRepository
  let files: NoteFileStore
  let lock: StorageLock

  public init(repository: any NoteRepository, files: NoteFileStore, lock: StorageLock) {
    self.repository = repository
    self.files = files
    self.lock = lock
  }

  // MARK: - Making one

  @concurrent
  public func make(
    at url: URL, now: Date = .now, answers: @escaping ReadAnswers = { _ in nil }
  ) async throws -> BackupResult {
    let notes = try await repository.allNotes()
    let zip = try ZipWriter(url: url)
    var result = BackupResult()
    var list = BackupList(createdAt: now, notes: [])
    for note in notes {
      guard let contents = await contents(of: note.id) else {
        result.failed += 1
        continue
      }
      try zip.add(BackupPath.original(note.id), contents.original)
      for (name, data) in contents.ink.sorted(by: { $0.key < $1.key }) {
        try zip.add(BackupPath.ink(note.id, name), data)
      }
      if contents.isInkDamaged { result.withoutInk += 1 }
      do {
        let saved = try await answers(note.id)
        if let saved { try zip.add(BackupPath.answers(note.id), saved) }
      } catch let error as ZipError {
        throw error
      } catch {
        result.withoutAnswers += 1
      }
      list.notes.append(.init(note, meta: contents.meta))
      result.saved += 1
    }
    try zip.add(BackupList.fileName, NoteFileStore.encoder.encode(list))
    try zip.finish()
    return result
  }

  private struct Contents: Sendable {
    let original: Data
    let ink: [String: Data]
    let isInkDamaged: Bool
    let meta: NoteMeta?
  }

  /// Nil when the note's page cannot be read. Damaged handwriting does not keep the page
  /// out; it is checked here, while the user can still do something about it.
  private func contents(of id: UUID) async -> Contents? {
    let files = self.files
    return await lock.run {
      guard let original = try? files.original(id: id) else { return nil }
      let ink = try? files.ink(id: id)
      let isSound = ink.map { $0.isEmpty || InkArchive.checked($0, from: id, for: id) != nil }
      return Contents(
        original: original, ink: ink ?? [:], isInkDamaged: isSound != true,
        meta: try? files.meta(id: id))
    }
  }
}
