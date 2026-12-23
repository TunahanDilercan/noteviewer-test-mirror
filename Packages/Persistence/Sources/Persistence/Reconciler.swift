import Foundation

/// What a reconciliation pass changed.
public struct ReconcileReport: Equatable, Sendable {
  /// Note directories that had no record and were restored from `meta.json`.
  public var recovered = 0
  /// Empty note directories without a record that were removed.
  public var removedFiles = 0
  /// Records whose files were missing and that were removed.
  public var removedRecords = 0
  /// Note directories without a record that could not be restored (missing, damaged,
  /// unreadable or foreign `meta.json`, no original, or a render copy that could not be
  /// rebuilt). Kept untouched apart from that render copy: they may hold
  /// the student's original or ink, and a later pass restores them once `meta.json` is
  /// valid again.
  public var keptUnrecoverable = 0

  public init(
    recovered: Int = 0, removedFiles: Int = 0, removedRecords: Int = 0,
    keptUnrecoverable: Int = 0
  ) {
    self.recovered = recovered
    self.removedFiles = removedFiles
    self.removedRecords = removedRecords
    self.keptUnrecoverable = keptUnrecoverable
  }
}

/// Why a reconciliation pass changed nothing.
public enum ReconcileError: Error, Equatable, Sendable {
  /// The notes folder exists but could not be listed.
  case inventoryUnreadable
  /// There are records but no notes folder at all. An interrupted delete removes one
  /// note's directory, never the folder, so the folder is unreachable rather than empty.
  case notesFolderMissing
}

/// Brings the database and the note files back in line at launch.
///
/// SwiftData and the file system cannot share a transaction (docs/07). Imports write
/// files first and the record second; deletes remove files first and the record second.
/// So after any interruption:
/// * files without a record are an unfinished import → restore it from `meta.json`;
/// * a record without files is an unfinished delete → remove the record.
///
/// It never deletes what it cannot account for:
/// * a directory without a record is restored only when its `meta.json` is readable and
///   names the same id, and once its render copy exists (a missing one is rebuilt from
///   the original); otherwise it is kept and counted (`keptUnrecoverable`). Only a
///   directory that was listed and found empty is removed;
/// * records are removed only when the notes folder was listed; an unreadable or missing
///   folder throws (`ReconcileError`) before anything changes.
///
/// Runs inside the shared `StorageLock`, so it never sees an import or delete from another
/// window half done and never purges their staging or trash folders.
public struct Reconciler: Sendable {
  private let repository: any NoteRepository
  private let files: NoteFileStore
  private let lock: StorageLock
  private let fallbackEncodings: [String.Encoding]

  /// - Parameter fallbackEncodings: for rebuilding a missing render copy from an
  ///   undeclared original (`DocumentDecoder.legacyFallbacks(forLanguageCode:)`).
  public init(
    repository: any NoteRepository, files: NoteFileStore, lock: StorageLock = StorageLock(),
    fallbackEncodings: [String.Encoding] = [.windowsCP1252]
  ) {
    self.repository = repository
    self.files = files
    self.lock = lock
    self.fallbackEncodings = fallbackEncodings
  }

  public func run() async throws -> ReconcileReport {
    let repository = self.repository
    let files = self.files
    let encodings = fallbackEncodings
    return try await lock.runThrowing {
      try await Self.reconcile(repository: repository, files: files, encodings: encodings)
    }
  }

  private static func reconcile(
    repository: any NoteRepository, files: NoteFileStore, encodings: [String.Encoding]
  )
    async throws -> ReconcileReport
  {
    let stored: Set<UUID>
    let recorded = try await repository.allIDs()
    switch try? files.inventory() {
    case nil:
      throw ReconcileError.inventoryUnreadable
    case .missing?:
      guard recorded.isEmpty else { throw ReconcileError.notesFolderMissing }
      return ReconcileReport()
    case .listed(let ids)?:
      stored = ids
    }

    var report = ReconcileReport()
    try files.purgeTemporaryItems()
    for id in stored.subtracting(recorded) {
      switch files.orphanContents(id: id) {
      case .recoverable(let meta):
        // A record only for a note that can be read: its render copy first.
        guard (try? files.ensureReadable(id: id, fallbackEncodings: encodings)) == true else {
          report.keptUnrecoverable += 1
          continue
        }
        try await repository.insert(meta.summary, deliveryID: meta.deliveryID)
        report.recovered += 1
      case .empty:
        if files.removeEmptyDirectory(id: id) {
          report.removedFiles += 1
        } else {
          report.keptUnrecoverable += 1
        }
      case .unrecoverable:
        report.keptUnrecoverable += 1
      }
    }
    for id in recorded.subtracting(stored) {
      try await repository.delete(id: id)
      report.removedRecords += 1
    }
    return report
  }
}

/// Deletes a note in the order the `Reconciler` expects: files first, then the record,
/// inside the shared `StorageLock`. If the record cannot be deleted the files are put
/// back, so a failed delete leaves the note as it was.
public struct NoteDeleter: Sendable {
  private let repository: any NoteRepository
  private let files: NoteFileStore
  private let lock: StorageLock

  public init(
    repository: any NoteRepository, files: NoteFileStore, lock: StorageLock = StorageLock()
  ) {
    self.repository = repository
    self.files = files
    self.lock = lock
  }

  public func delete(id: UUID) async throws {
    let repository = self.repository
    let files = self.files
    try await lock.runThrowing {
      let trashed = try files.moveToTrash(id: id)
      do {
        try await repository.delete(id: id)
      } catch {
        if let trashed { try files.restoreFromTrash(trashed, id: id) }
        throw error
      }
      if let trashed { files.removeTrashed(trashed) }
    }
  }
}
