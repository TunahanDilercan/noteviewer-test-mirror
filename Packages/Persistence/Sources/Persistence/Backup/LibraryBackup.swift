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
}

public struct RestoreResult: Equatable, Sendable {
  public var added: [NoteSummary] = []
  /// Notes that were here without handwriting and got it back.
  public var gotHandwriting: Set<UUID> = []
  /// Notes that were here already; nothing about them was changed.
  public var kept = 0
  public var failed = 0
  /// Notes that were added, but whose saved quiz answers did not come back.
  public var withoutAnswers = 0

  public init() {}
}

/// All notes in one file, and back: the notes as they were received, handwriting, folders,
/// favorites and saved answers. Restoring only adds what is missing. A note that is on the
/// device keeps its own state, so the same backup can be restored twice.
public struct LibraryBackup: Sendable {
  /// Saved quiz answers live in WebKit, which only the app has.
  public typealias ReadAnswers = @Sendable (UUID) async throws -> Data?
  public typealias WriteAnswers = @Sendable (UUID, Data) async throws -> Void

  private let repository: any NoteRepository
  private let files: NoteFileStore
  private let lock: StorageLock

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
    let meta: NoteMeta?
  }

  /// Nil when anything of the note cannot be read: half a note in a backup would only be
  /// noticed when it is needed.
  private func contents(of id: UUID) async -> Contents? {
    let files = self.files
    return await lock.run {
      guard let original = try? files.original(id: id), let ink = try? files.ink(id: id) else {
        return nil
      }
      return Contents(original: original, ink: ink, meta: try? files.meta(id: id))
    }
  }

  // MARK: - Restoring

  @concurrent
  public func restore(
    from url: URL, fallbackEncodings: [String.Encoding],
    answers: @escaping WriteAnswers = { _, _ in }
  ) async throws -> RestoreResult {
    let zip: ZipReader
    let list: BackupList
    do {
      zip = try ZipReader(url: url)
      guard let data = try zip.data(BackupList.fileName) else { throw BackupError.unreadable }
      list = try NoteFileStore.decoder.decode(BackupList.self, from: data)
      guard list.format <= BackupList.currentFormat else { throw BackupError.unreadable }
    } catch {
      throw BackupError.unreadable
    }
    var result = RestoreResult()
    for note in list.notes {
      do {
        switch try await restore(note, from: zip, fallbackEncodings: fallbackEncodings) {
        case .added(let summary):
          result.added.append(summary)
          guard let saved = try? zip.data(BackupPath.answers(note.id)) else { break }
          do {
            // They belong to the page's address, which holds the note's id.
            guard summary.id == note.id else { throw BackupError.unreadable }
            try await answers(note.id, saved)
          } catch {
            result.withoutAnswers += 1
          }
        case .gotHandwriting: result.gotHandwriting.insert(note.id)
        case .kept: result.kept += 1
        }
      } catch {
        result.failed += 1
      }
    }
    return result
  }

  private enum Outcome: Sendable {
    case added(NoteSummary)
    case gotHandwriting
    case kept
  }

  /// What the archive holds of one note.
  private struct Stored: Sendable {
    let original: Data
    let ink: [String: Data]
    var hasWriting: Bool { !InkArchive.isBlank(ink) }
  }

  private func restore(
    _ note: BackupList.Note, from zip: ZipReader, fallbackEncodings: [String.Encoding]
  ) async throws -> Outcome {
    guard let original = try zip.data(BackupPath.original(note.id)) else {
      throw BackupError.unreadable
    }
    var ink: [String: Data] = [:]
    for name in BackupPath.inkFiles(note.id, in: zip.names) {
      ink[name] = try zip.data(BackupPath.ink(note.id, name))
    }
    // The same check every new note passes: a backup file can come from anyone.
    let prepared = try DocumentPreparer.prepare(
      .file(original, filename: note.originalFilename),
      fallbackEncodings: NoteFileStore.encodings(note.guessedEncoding) + fallbackEncodings)
    return try await store(note, prepared, Stored(original: original, ink: ink))
  }

  private func store(
    _ note: BackupList.Note, _ prepared: PreparedDocument, _ stored: Stored
  ) async throws -> Outcome {
    let files = self.files
    let repository = self.repository
    return try await lock.runThrowing {
      var id = note.id
      if try await repository.note(id: id) != nil,
        try files.original(id: id) != stored.original
      {
        // The sample note has one id in every language, but not the same page. What was
        // written on the other one comes back as a note of its own.
        guard stored.hasWriting else { return .kept }
        id = Self.copyID(of: id, original: stored.original)
      }
      var ink = stored.ink
      if !ink.isEmpty {
        guard let checked = InkArchive.checked(ink, from: note.id, for: id) else {
          throw BackupError.unreadable
        }
        ink = checked
      }
      if try await repository.note(id: id) != nil {
        // Also a new device has the sample note, only without what was written on it.
        guard stored.hasWriting, InkArchive.isBlank(try files.ink(id: id)) else { return .kept }
        try files.addInk(ink, to: id)
        return .gotHandwriting
      }
      return .added(try await Self.add(note, prepared, ink, as: id, files, repository))
    }
  }

  private static func add(
    _ note: BackupList.Note, _ prepared: PreparedDocument, _ ink: [String: Data], as id: UUID,
    _ files: NoteFileStore, _ repository: any NoteRepository
  ) async throws -> NoteSummary {
    let summary = note.summary(as: id, prepared)
    var deliveryID = id == note.id ? note.deliveryID : nil
    if let taken = deliveryID, try await repository.note(deliveryID: taken) != nil {
      deliveryID = nil
    }
    let meta = NoteMeta(
      summary, deliveryID: deliveryID, guessedEncoding: prepared.guessedEncoding)
    try files.create(
      id: id, original: prepared.original, render: prepared.render, meta: meta, ink: ink)
    do {
      try await repository.insert(summary, deliveryID: deliveryID)
    } catch {
      try? files.delete(id: id)
      throw error
    }
    return summary
  }

  /// The same for the same page every time, so restoring twice still makes one note.
  static func copyID(of id: UUID, original: Data) -> UUID {
    func hash(_ seed: UInt64) -> UInt64 {
      var value = seed
      for byte in Data(id.uuidString.utf8) { value = (value ^ UInt64(byte)) &* 0x100_0000_01b3 }
      for byte in original { value = (value ^ UInt64(byte)) &* 0x100_0000_01b3 }
      return value
    }
    let halves = [hash(0xcbf2_9ce4_8422_2325), hash(0x9ae1_6a3b_2f90_404f)]
    let bytes = halves.flatMap { half in (0..<8).map { UInt8(truncatingIfNeeded: half >> ($0 * 8)) }
    }
    return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
  }
}
