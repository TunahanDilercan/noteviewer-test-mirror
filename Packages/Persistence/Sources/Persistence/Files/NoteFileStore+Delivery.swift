import Foundation

/// What `NoteFileStore.resumeDelivery` found in a delivery's note directory.
public enum DeliveryFolder: Equatable, Sendable {
  /// No directory yet: write the note's files as usual.
  case absent
  /// The directory is this delivery's note (verified, or its metadata rebuilt): insert
  /// this record and keep the files as they are.
  case resumed(NoteSummary)
  /// The directory cannot be shown to belong to this delivery. Nothing was changed; the
  /// delivery stays in the inbox.
  case kept(KeptReason)

  public enum KeptReason: Equatable, Sendable {
    /// `meta.json` is readable and names another note or delivery.
    case foreignMetadata
    /// The stored original differs from the delivery's bytes (whatever `meta.json` says).
    case differentOriginal
    /// No regular `original.html` (missing, a directory, a link).
    case noOriginal
    /// Something could not be examined or read (permissions, data protection, I/O,
    /// `meta.json` that is not a regular file). Nothing can be concluded.
    case unreadable
    /// `render.html` is a directory, a link or cannot be read: it is left alone, and the
    /// note would not open.
    case renderNotReadable
  }
}

extension NoteFileStore {
  /// Picks up a delivery whose files were written by an earlier, interrupted attempt,
  /// without touching the student's original or ink. Nothing is written before all of
  /// this is checked:
  /// * `matchOriginal` (App Group deliveries): the stored original must be byte for byte
  ///   the delivery's, whatever `meta.json` says. Without it (the bundled sample, whose
  ///   bytes change with the app's language), valid metadata for this note and delivery
  ///   is enough;
  /// * missing or undecodable `meta.json` always needs the same bytes; the damaged file
  ///   is kept next to it (`meta.json.damaged-<uuid>`), then rebuilt from `fresh`;
  /// * the render copy must be usable (`renderCopy`): an absent or empty one is rebuilt
  ///   from the stored original; a directory, a link or an unreadable one keeps it all;
  /// * anything else → kept, nothing changed.
  ///
  /// Throws only when a repair write fails; then too the original and ink are untouched.
  public func resumeDelivery(
    id: UUID, deliveryID: UUID?, original: Data, matchOriginal: Bool,
    fallbackEncodings: [String.Encoding], fresh: NoteSummary
  ) throws -> DeliveryFolder {
    if let early = folderOutcome(id: id) { return early }
    let state = metaState(id: id)
    switch state {
    case .valid(let meta) where meta.id != id || meta.deliveryID != deliveryID:
      return .kept(.foreignMetadata)
    case .unreadable:
      return .kept(.unreadable)
    case .valid, .missing, .undecodable:
      break
    }
    var needsSameBytes = matchOriginal
    if case .valid = state {} else { needsSameBytes = true }
    if needsSameBytes {
      guard let stored = try? Data(contentsOf: originalURL(for: id)) else {
        return .kept(.unreadable)
      }
      guard stored == original else { return .kept(.differentOriginal) }
    }
    if renderCopy(id: id) == .blocked { return .kept(.renderNotReadable) }

    var summary = fresh
    if case .valid(let meta) = state {
      summary = meta.summary
    } else {
      if case .undecodable(let damaged) = state {
        try damaged.write(
          to: directory(for: id).appending(path: "\(Self.metaName).damaged-\(UUID().uuidString)"),
          options: .withoutOverwriting)
      }
      try Self.encoder.encode(NoteMeta(fresh, deliveryID: deliveryID))
        .write(to: metaURL(for: id), options: .atomic)
    }
    guard try ensureReadable(id: id, fallbackEncodings: fallbackEncodings) else {
      return .kept(.renderNotReadable)
    }
    return .resumed(summary)
  }

  /// `.absent` with no directory, `.kept` when the directory or its original is not
  /// usable; nil to go on.
  private func folderOutcome(id: UUID) -> DeliveryFolder? {
    switch Self.entry(at: directory(for: id)) {
    case .absent: return .absent
    case .directory: break
    case .file, .other, .unknown: return .kept(.unreadable)
    }
    switch Self.entry(at: originalURL(for: id)) {
    case .file: return nil
    case .absent, .directory, .other: return .kept(.noOriginal)
    case .unknown: return .kept(.unreadable)
    }
  }

  /// Whether a note already bound to a delivery can be its note: a regular, readable
  /// original (byte for byte `expectedOriginal`, for App Group deliveries) and a usable
  /// render copy (`ensureReadable`). Otherwise false: the delivery is not done.
  public func finishDelivered(
    id: UUID, expectedOriginal: Data?, fallbackEncodings: [String.Encoding]
  ) throws -> Bool {
    guard Self.entry(at: originalURL(for: id)) == .file,
      let stored = try? Data(contentsOf: originalURL(for: id))
    else { return false }
    if let expectedOriginal, stored != expectedOriginal { return false }
    return try ensureReadable(id: id, fallbackEncodings: fallbackEncodings)
  }

  /// What the note's render copy is, for every path that decides whether a note can be
  /// read (launch repair, a half-finished delivery, a saved delivery).
  enum RenderCopy: Equatable {
    /// A regular file with content.
    case readable
    /// Absent, or an empty regular file: rebuilt from the original.
    case needsBuild
    /// A directory, a link, a special file, or it cannot be read: left alone.
    case blocked
  }

  func renderCopy(id: UUID) -> RenderCopy {
    let url = renderURL(for: id)
    switch Self.entry(at: url) {
    case .absent: return .needsBuild
    case .file: break
    case .directory, .other, .unknown: return .blocked
    }
    guard let handle = try? FileHandle(forReadingFrom: url) else { return .blocked }
    defer { try? handle.close() }
    do {
      // nil or empty at the end of an empty file; only a thrown error is unreadable.
      let first = try handle.read(upToCount: 1)
      return (first?.isEmpty ?? true) ? .needsBuild : .readable
    } catch {
      return .blocked
    }
  }

  /// Makes sure the note can be read: an absent or empty render copy is rebuilt from the
  /// stored original (the caller has verified it) and published whole. Returns false,
  /// changing nothing, when the copy is blocked. Throws when the rebuild fails.
  public func ensureReadable(id: UUID, fallbackEncodings: [String.Encoding]) throws -> Bool {
    switch renderCopy(id: id) {
    case .readable: return true
    case .blocked: return false
    case .needsBuild:
      try regenerateRender(id: id, fallbackEncodings: fallbackEncodings)
      return true
    }
  }

  private enum MetaState {
    case missing
    case valid(NoteMeta)
    /// Read, but not valid metadata (the bytes are kept before it is rebuilt).
    case undecodable(Data)
    case unreadable
  }

  private func metaState(id: UUID) -> MetaState {
    let url = metaURL(for: id)
    switch Self.entry(at: url) {
    case .absent: return .missing
    case .file: break
    case .directory, .other, .unknown: return .unreadable
    }
    guard let data = try? Data(contentsOf: url) else { return .unreadable }
    guard let meta = try? Self.decoder.decode(NoteMeta.self, from: data) else {
      return .undecodable(data)
    }
    return .valid(meta)
  }
}
