import Core
import Foundation

extension LibraryBackup {
  /// What is read from the archive at most. The file can come from anyone, and an entry
  /// is in memory as a whole.
  enum Limit {
    static let list = 32 << 20
    static let answers = 64 << 20
    /// All ink files of one note together.
    static let ink = 200 << 20
  }

  /// `hasAnswers` tells for a note that was here already whether its page may have saved
  /// something: that is never replaced.
  @concurrent
  public func restore(
    from url: URL, fallbackEncodings: [String.Encoding],
    hasAnswers: @escaping @Sendable (UUID) async -> Bool = { _ in false },
    answers: @escaping WriteAnswers = { _, _ in }
  ) async throws -> RestoreResult {
    let zip: ZipReader
    let list: BackupList
    do {
      zip = try ZipReader(url: url)
      guard let data = try zip.data(BackupList.fileName, limit: Limit.list) else {
        throw BackupError.unreadable
      }
      list = try NoteFileStore.decoder.decode(BackupList.self, from: data)
      guard list.format <= BackupList.currentFormat else { throw BackupError.unreadable }
    } catch {
      throw BackupError.unreadable
    }
    var result = RestoreResult()
    for note in list.notes {
      do {
        let outcome = try await restore(note, from: zip, fallbackEncodings: fallbackEncodings)
        result.count(outcome)
        guard
          await putBackAnswers(
            of: note.id, outcome, from: zip, hasAnswers: hasAnswers, write: answers)
        else {
          result.withoutAnswers += 1
          continue
        }
      } catch {
        result.failed += 1
      }
    }
    return result
  }

  /// False when the backup has answers for the note that did not come back.
  private func putBackAnswers(
    of id: UUID, _ outcome: Outcome, from zip: ZipReader,
    hasAnswers: @Sendable (UUID) async -> Bool, write: WriteAnswers
  ) async -> Bool {
    let name = BackupPath.answers(id)
    guard zip.names.contains(name) else { return true }
    // They belong to the page's address, which holds the note's id.
    guard outcome.id == id, outcome.isSamePage else { return outcome.change == .kept }
    if outcome.wasHere, await hasAnswers(id) { return outcome.change == .kept }
    do {
      guard let saved = try zip.data(name, limit: Limit.answers) else { return true }
      try await write(id, saved)
      return true
    } catch {
      return false
    }
  }

  /// What became of one note.
  struct Outcome: Sendable {
    enum Change: Equatable, Sendable {
      case added(NoteSummary)
      case completed
      case kept
    }

    /// The note on this device; not always the id it has in the backup.
    let id: UUID
    let change: Change
    /// The page on this device is the one in the backup.
    var isSamePage = true
    var isInkLost = false
    /// Its files were here before, so its page may have saved answers since.
    var wasHere = true
  }

  /// What the archive holds of one note.
  private struct Stored: Sendable {
    let original: Data
    /// Checked; empty when there is none or it is damaged.
    let ink: [String: Data]
    let isInkDamaged: Bool
    var hasWriting: Bool { !InkArchive.isBlank(ink) }

    /// The same handwriting for a note with another id.
    func moved(from id: UUID, to target: UUID) throws -> Stored {
      guard !ink.isEmpty else { return self }
      guard let moved = InkArchive.checked(ink, from: id, for: target) else {
        throw BackupError.unreadable
      }
      return Stored(original: original, ink: moved, isInkDamaged: false)
    }
  }

  private func restore(
    _ note: BackupList.Note, from zip: ZipReader, fallbackEncodings: [String.Encoding]
  ) async throws -> Outcome {
    let original = try zip.data(
      BackupPath.original(note.id), limit: DocumentDecoder.defaultMaxBytes)
    guard let original else { throw BackupError.unreadable }
    // The same check every new note passes: a backup file can come from anyone.
    let encodings = NoteFileStore.encodings(note.guessedEncoding) + fallbackEncodings
    let prepared = try DocumentPreparer.prepare(
      .file(original, filename: note.originalFilename), fallbackEncodings: encodings)
    let ink = Self.ink(of: note.id, in: zip)
    let stored = Stored(original: original, ink: ink ?? [:], isInkDamaged: ink == nil)
    return try await store(note, prepared, stored, encodings)
  }

  /// Nil when the handwriting is damaged or too large: the page comes back without it.
  private static func ink(of id: UUID, in zip: ZipReader) -> [String: Data]? {
    var ink: [String: Data] = [:]
    var room = Limit.ink
    for name in BackupPath.inkFiles(id, in: zip.names) {
      guard let data = try? zip.data(BackupPath.ink(id, name), limit: room) else { return nil }
      ink[name] = data
      room -= data.count
    }
    return ink.isEmpty ? [:] : InkArchive.checked(ink, from: id, for: id)
  }

  private func store(
    _ note: BackupList.Note, _ prepared: PreparedDocument, _ stored: Stored,
    _ encodings: [String.Encoding]
  ) async throws -> Outcome {
    let files = self.files
    let repository = self.repository
    return try await lock.runThrowing {
      if try await repository.note(id: note.id) != nil {
        let isRepaired = try files.putBackOriginal(
          id: note.id, original: stored.original, render: prepared.render)
        if try files.original(id: note.id) == stored.original {
          return try Self.complete(note.id, stored, isRepaired: isRepaired, files)
        }
        // The sample note has one id in every language, but not the same page. What was
        // written on the other one comes back as a note of its own.
        guard stored.hasWriting else {
          return Outcome(id: note.id, change: .kept, isSamePage: false)
        }
      } else {
        let added = try await Self.add(
          note, prepared, stored, as: note.id, files, repository, encodings)
        if let added { return added }
        // Files without a note are in its place, and they are not the ones in the backup.
      }
      let id = Self.copyID(of: note.id, original: stored.original)
      let moved = try stored.moved(from: note.id, to: id)
      if try await repository.note(id: id) != nil {
        return try Self.complete(id, moved, isRepaired: false, files)
      }
      guard
        let added = try await Self.add(note, prepared, moved, as: id, files, repository, encodings)
      else { throw BackupError.unreadable }
      return added
    }
  }

  /// The note is here already. Also a new device has the sample note, only without what was
  /// written on it.
  private static func complete(
    _ id: UUID, _ stored: Stored, isRepaired: Bool, _ files: NoteFileStore
  ) throws -> Outcome {
    // Handwriting that cannot be read is still there, and stays.
    let isBlank = (try? files.ink(id: id)).map(InkArchive.isBlank) ?? false
    let addsInk = stored.hasWriting && isBlank
    if addsInk { try files.addInk(stored.ink, to: id) }
    return Outcome(
      id: id, change: addsInk || isRepaired ? .completed : .kept,
      isInkLost: stored.isInkDamaged && isBlank)
  }

  /// Nil when the place is taken by files that are not this note's. They are left alone:
  /// they may be all that is left of another one.
  private static func add(
    _ note: BackupList.Note, _ prepared: PreparedDocument, _ stored: Stored, as id: UUID,
    _ files: NoteFileStore, _ repository: any NoteRepository, _ encodings: [String.Encoding]
  ) async throws -> Outcome? {
    let summary = note.summary(as: id, prepared)
    var deliveryID = id == note.id ? note.deliveryID : nil
    if let taken = deliveryID, try await repository.note(deliveryID: taken) != nil {
      deliveryID = nil
    }
    // The note's folder may still be here while the library lost it, e.g. because of a
    // damaged `meta.json`. Its handwriting is newer than the one in the backup.
    let found = try files.resumeDelivery(
      id: id, deliveryID: deliveryID, original: stored.original, matchOriginal: true,
      fallbackEncodings: encodings, fresh: summary)
    switch found {
    case .kept: return nil
    case .resumed:
      try await repository.insert(summary, deliveryID: deliveryID)
      let done = try complete(id, stored, isRepaired: true, files)
      return Outcome(id: id, change: .added(summary), isInkLost: done.isInkLost)
    case .absent: break
    }
    let meta = NoteMeta(
      summary, deliveryID: deliveryID, guessedEncoding: prepared.guessedEncoding)
    try files.create(
      id: id, original: prepared.original, render: prepared.render, meta: meta, ink: stored.ink)
    do {
      try await repository.insert(summary, deliveryID: deliveryID)
    } catch {
      try? files.delete(id: id)
      throw error
    }
    return Outcome(
      id: id, change: .added(summary), isInkLost: stored.isInkDamaged, wasHere: false)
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

extension RestoreResult {
  fileprivate mutating func count(_ outcome: LibraryBackup.Outcome) {
    switch outcome.change {
    case .added(let summary): added.append(summary)
    case .completed: completed.insert(outcome.id)
    case .kept: kept += 1
    }
    if outcome.isInkLost { withoutInk += 1 }
  }
}
