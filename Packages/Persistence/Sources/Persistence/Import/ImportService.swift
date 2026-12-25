import Core
import Foundation

/// One thing to import, from any entry point (docs/05 §2: one import path for all).
public struct ImportRequest: Sendable {
  /// File bytes or text; the same rules the share extension checks with.
  public typealias Payload = ImportPayload

  public var payload: Payload
  public var source: SourceKind
  /// Share-extension delivery id. The note's id is derived from it, so importing the
  /// same delivery again (concurrently, or after an interruption) yields the same note.
  public var deliveryID: UUID?
  /// Legacy encodings for undeclared files, from the user's language
  /// (`DocumentDecoder.legacyFallbacks(forLanguageCode:)`).
  public var fallbackEncodings: [String.Encoding]

  public init(
    payload: Payload,
    source: SourceKind,
    deliveryID: UUID? = nil,
    fallbackEncodings: [String.Encoding] = [.windowsCP1252]
  ) {
    self.payload = payload
    self.source = source
    self.deliveryID = deliveryID
    self.fallbackEncodings = fallbackEncodings
  }
}

public enum ImportError: Error, Equatable, Sendable {
  /// The content cannot become a note (empty, not HTML, undecodable, too large).
  /// Permanent: retrying the same content fails the same way.
  case content(CoreError)
  /// Writing files or the database failed. Temporary: a delivery stays retryable.
  case storage
}

/// Turns raw input into a stored note: prepare (pure, `DocumentPreparer`) → write files
/// atomically → insert the record, inside the shared `StorageLock`.
///
/// Deliveries are idempotent (review finding 2): the same delivery id always maps to the
/// same note id; concurrent calls share one in-flight import; a retry after an
/// interruption reuses files that were already written.
public actor ImportService {
  private let repository: any NoteRepository
  private let files: NoteFileStore
  private let lock: StorageLock
  private let maxBytes: Int
  private let now: @Sendable () -> Date
  private var inFlight: [UUID: Task<Result<NoteSummary, ImportError>, Never>] = [:]

  public init(
    repository: any NoteRepository,
    files: NoteFileStore,
    lock: StorageLock = StorageLock(),
    maxBytes: Int = DocumentDecoder.defaultMaxBytes,
    now: @escaping @Sendable () -> Date = { .now }
  ) {
    self.repository = repository
    self.files = files
    self.lock = lock
    self.maxBytes = maxBytes
    self.now = now
  }

  public func importNote(_ request: ImportRequest) async throws(ImportError) -> NoteSummary {
    guard let deliveryID = request.deliveryID else {
      return try await perform(request).get()
    }
    if let running = inFlight[deliveryID] {
      return try await running.value.get()
    }
    let task = Task { await self.perform(request) }
    inFlight[deliveryID] = task
    let result = await task.value
    inFlight[deliveryID] = nil
    return try result.get()
  }

  private func perform(_ request: ImportRequest) async -> Result<NoteSummary, ImportError> {
    let prepared: PreparedDocument
    do {
      prepared = try DocumentPreparer.prepare(
        request.payload, fallbackEncodings: request.fallbackEncodings, maxBytes: maxBytes)
    } catch {
      return .failure(.content(error))
    }

    let deliveryID = request.deliveryID
    let id = deliveryID ?? UUID()
    let fresh = NoteSummary(
      id: id,
      title: prepared.title,
      source: request.source,
      originalFilename: prepared.filename,
      byteSize: prepared.original.count,
      language: prepared.language,
      requiresNetwork: prepared.requiresNetwork,
      createdAt: now()
    )
    let files = self.files
    let repository = self.repository
    let encodings = request.fallbackEncodings

    return await lock.run {
      await Self.store(
        prepared, fresh: fresh, deliveryID: deliveryID, encodings: encodings, files: files,
        repository: repository)
    }
  }

  /// Writes the files and the record, once per delivery. Runs inside the storage lock.
  private static func store(
    _ prepared: PreparedDocument, fresh: NoteSummary, deliveryID: UUID?,
    encodings: [String.Encoding], files: NoteFileStore, repository: any NoteRepository
  ) async -> Result<NoteSummary, ImportError> {
    let id = fresh.id
    var summary = fresh
    var writesFiles = true
    if let deliveryID {
      switch await bind(
        prepared, fresh: fresh, deliveryID: deliveryID, encodings: encodings, files: files,
        repository: repository)
      {
      case .done(let note): return .success(note)
      case .waits: return .failure(.storage)
      case .writeFiles: break
      case .insert(let stored):
        summary = stored
        writesFiles = false
      }
    }
    if writesFiles {
      do {
        try files.create(
          id: id, original: prepared.original, render: prepared.render,
          meta: NoteMeta(
            summary, deliveryID: deliveryID, guessedEncoding: prepared.guessedEncoding))
      } catch {
        return .failure(.storage)
      }
    }
    do {
      try await repository.insert(summary, deliveryID: deliveryID)
    } catch {
      // A delivery keeps its complete files so the retry (or launch reconciliation)
      // can finish it; a one-off import leaves nothing behind.
      if deliveryID == nil { try? files.delete(id: id) }
      return .failure(.storage)
    }
    return .success(summary)
  }

  private enum Binding {
    /// Bound to its own record and readable.
    case done(NoteSummary)
    /// Not provably this delivery's, or not readable yet: it waits in the inbox.
    case waits
    /// Nothing on disk yet.
    case writeFiles
    /// Its own files are on disk (verified or repaired): insert this record.
    case insert(NoteSummary)
  }

  /// A delivery is done only when it is bound to its own record and that note can be
  /// read; until then it waits in the inbox:
  /// * saved before (older versions could give the note another id) → that note, once
  ///   it holds this delivery's original and has a render copy (`finishDelivered`);
  /// * the delivery's UUID belongs to another record → waits; that record is untouched;
  /// * files left by an interrupted attempt are reused only when they are shown to be
  ///   this delivery's (`NoteFileStore.resumeDelivery`);
  /// * a lookup or repair that fails → waits.
  private static func bind(
    _ prepared: PreparedDocument, fresh: NoteSummary, deliveryID: UUID,
    encodings: [String.Encoding], files: NoteFileStore, repository: any NoteRepository
  ) async -> Binding {
    // App Group deliveries carry the bytes they were saved from; the bundled sample's
    // bytes change with the app's language, and it is still the same note.
    let matchOriginal = fresh.source == .shareExtension
    do {
      if let existing = try await repository.note(deliveryID: deliveryID) {
        let done = try files.finishDelivered(
          id: existing.id, expectedOriginal: matchOriginal ? prepared.original : nil,
          fallbackEncodings: encodings)
        return done ? .done(existing) : .waits
      }
      if try await repository.note(id: fresh.id) != nil { return .waits }
      switch try files.resumeDelivery(
        id: fresh.id, deliveryID: deliveryID, original: prepared.original,
        matchOriginal: matchOriginal, fallbackEncodings: encodings, fresh: fresh)
      {
      case .absent: return .writeFiles
      case .resumed(let stored): return .insert(stored)
      case .kept: return .waits
      }
    } catch {
      return .waits
    }
  }
}
