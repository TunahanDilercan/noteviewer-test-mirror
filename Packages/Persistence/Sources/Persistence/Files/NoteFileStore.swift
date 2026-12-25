import Core
import Foundation

/// Recovery metadata written next to each note, so the library can be rebuilt from disk
/// if the database and the files ever disagree (see `Reconciler`).
public struct NoteMeta: Codable, Equatable, Sendable {
  public var id: UUID
  public var title: String
  public var source: SourceKind
  public var originalFilename: String?
  public var byteSize: Int
  public var language: String?
  public var requiresNetwork: Bool
  public var createdAt: Date
  public var deliveryID: UUID?
  public var folder: String?
  /// `PreparedDocument.guessedEncoding`, by its number.
  public var guessedEncoding: UInt?

  public init(
    _ summary: NoteSummary, deliveryID: UUID?, guessedEncoding: String.Encoding? = nil
  ) {
    id = summary.id
    title = summary.title
    source = summary.source
    originalFilename = summary.originalFilename
    byteSize = summary.byteSize
    language = summary.language
    requiresNetwork = summary.requiresNetwork
    createdAt = summary.createdAt
    self.deliveryID = deliveryID
    folder = summary.folder
    self.guessedEncoding = guessedEncoding?.rawValue
  }

  public var summary: NoteSummary {
    NoteSummary(
      id: id, title: title, source: source, originalFilename: originalFilename,
      byteSize: byteSize, language: language, requiresNetwork: requiresNetwork,
      createdAt: createdAt, folder: folder)
  }
}

/// What the notes folder holds (`NoteFileStore.inventory()`).
public enum NotesInventory: Equatable, Sendable {
  /// The folder does not exist (nothing was ever imported on this device).
  case missing
  /// The folder was listed: the IDs of its note directories.
  case listed(Set<UUID>)
}

/// The notes folder exists but could not be listed (permissions, data protection, a
/// damaged disk). Nothing may be concluded from it.
public struct InventoryUnreadable: Error, Equatable, Sendable {
  public let underlying: String
}

/// A note directory without a database record (`NoteFileStore.orphanContents(id:)`).
public enum OrphanContents: Equatable, Sendable {
  /// An original and a readable `meta.json` for this same id: the note can be restored.
  case recoverable(NoteMeta)
  /// Listed and holds nothing: safe to remove.
  case empty
  /// Anything else: missing, damaged, unreadable or foreign metadata, no original, or a
  /// directory that cannot be listed. It may hold the student's original or ink, so it
  /// is kept as it is.
  case unrecoverable
}

/// Note files on disk (docs/13 §6):
///
///     <root>/<uuid>/original.html   bytes as received — never modified
///     <root>/<uuid>/render.html     sandboxed copy the reader loads (regenerable)
///     <root>/<uuid>/meta.json       recovery metadata
///
/// Writes go to `<root>/.staging/<uuid>` and are moved into place in one rename, so a
/// note directory is either complete or absent. Deletes move the directory to
/// `<root>/.trash` first for the same reason.
public struct NoteFileStore: Sendable {
  public static let originalName = "original.html"
  public static let renderName = "render.html"
  public static let metaName = "meta.json"
  public static let inkDirectoryName = "ink"

  public let root: URL
  /// Test seam: makes render-copy writes fail (nil in the app).
  let renderWriteFaults: WriteFaults?

  public init(root: URL) {
    self.init(root: root, renderWriteFaults: nil)
  }

  init(root: URL, renderWriteFaults: WriteFaults?) {
    self.root = root
    self.renderWriteFaults = renderWriteFaults
  }

  /// `Application Support/Notes` in the app container.
  public static func applicationSupport() throws -> NoteFileStore {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return NoteFileStore(root: base.appending(path: "Notes", directoryHint: .isDirectory))
  }

  public func directory(for id: UUID) -> URL {
    root.appending(path: id.uuidString, directoryHint: .isDirectory)
  }

  public func originalURL(for id: UUID) -> URL {
    directory(for: id).appending(path: Self.originalName)
  }

  public func renderURL(for id: UUID) -> URL {
    directory(for: id).appending(path: Self.renderName)
  }

  /// Ink (Phase 1P) lives inside the note's own directory: keyed by note id, never by
  /// title, and removed together with the note.
  public func inkDirectory(for id: UUID) -> URL {
    directory(for: id).appending(path: Self.inkDirectoryName, directoryHint: .isDirectory)
  }

  // MARK: - Writing

  /// Atomically creates the note directory with all three files, and its handwriting when
  /// it comes from a backup.
  public func create(
    id: UUID, original: Data, render: String, meta: NoteMeta, ink: [String: Data] = [:]
  ) throws {
    let fileManager = FileManager.default
    let staging = stagingRoot.appending(path: id.uuidString, directoryHint: .isDirectory)
    try? fileManager.removeItem(at: staging)
    try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)

    try original.write(to: staging.appending(path: Self.originalName), options: .atomic)
    try Data(render.utf8).write(to: staging.appending(path: Self.renderName), options: .atomic)
    try Self.encoder.encode(meta).write(
      to: staging.appending(path: Self.metaName), options: .atomic)
    let inkFolder = staging.appending(path: Self.inkDirectoryName, directoryHint: .isDirectory)
    try Self.write(ink, to: inkFolder)

    try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    try fileManager.moveItem(at: staging, to: directory(for: id))
  }

  /// Puts the page of a note back whose original is gone, from a backup. Returns whether it
  /// was: an original that is there, readable or not, is never touched.
  func putBackOriginal(id: UUID, original: Data, render: String) throws -> Bool {
    let url = originalURL(for: id)
    guard Self.entry(at: url) == .absent else { return false }
    try FileManager.default.createDirectory(
      at: directory(for: id), withIntermediateDirectories: true)
    try publishRender(render, id: id)
    try original.write(to: url, options: .withoutOverwriting)
    return true
  }

  /// Rebuilds the render copy from the stored original (a lost or unreadable render
  /// file, or a `SandboxPreparer.version` bump). The original itself is never touched.
  public func regenerateRender(id: UUID, fallbackEncodings: [String.Encoding]) throws {
    let known = Self.encodings((try? meta(id: id))?.guessedEncoding)
    let prepared = try DocumentPreparer.prepare(
      .file(original(id: id), filename: nil), fallbackEncodings: known + fallbackEncodings)
    try replaceRender(id: id, with: prepared.render)
  }

  /// A stored encoding, if it is one this system has.
  static func encodings(_ stored: UInt?) -> [String.Encoding] {
    let encoding = stored.map(String.Encoding.init(rawValue:))
    return String.availableStringEncodings.filter { $0 == encoding }
  }

  /// Whether a render copy exists but was made by an older `SandboxPreparer` version.
  /// A missing or unreadable copy is not "stale": the reader reports it and its Reload
  /// rebuilds it. Reads only the start of the file.
  public func isRenderStale(id: UUID) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: renderURL(for: id)),
      let head = try? handle.read(upToCount: 4096)
    else { return false }
    try? handle.close()
    return !SandboxPreparer.isCurrent(head: String(decoding: head, as: UTF8.self))
  }

  /// Replaces the render copy (after a `SandboxPreparer.version` bump).
  public func replaceRender(id: UUID, with render: String) throws {
    try publishRender(render, id: id)
  }

  /// Writes the whole render copy next to its place, then moves it in (atomic): the
  /// reader never sees half a copy.
  func publishRender(_ render: String, id: UUID) throws {
    if renderWriteFaults?.take() == true { throw CocoaError(.fileWriteUnknown) }
    try Data(render.utf8).write(to: renderURL(for: id), options: .atomic)
  }

  // MARK: - Reading

  public func original(id: UUID) throws -> Data {
    try Data(contentsOf: originalURL(for: id))
  }

  public func meta(id: UUID) throws -> NoteMeta {
    try Self.decoder.decode(
      NoteMeta.self, from: Data(contentsOf: directory(for: id).appending(path: Self.metaName)))
  }

  /// Whether the note directory holds an original and its metadata, both regular files.
  public func isComplete(id: UUID) -> Bool {
    Self.entry(at: originalURL(for: id)) == .file
      && Self.entry(at: metaURL(for: id)) == .file
  }

  func metaURL(for id: UUID) -> URL {
    directory(for: id).appending(path: Self.metaName)
  }

  /// IDs of every note directory (staging and trash excluded); empty when the notes
  /// folder does not exist yet. Throws when it exists but cannot be listed.
  public func storedIDs() throws -> Set<UUID> {
    switch try inventory() {
    case .missing: []
    case .listed(let ids): ids
    }
  }

  /// What the notes folder holds. An unreadable folder throws `InventoryUnreadable`
  /// instead of looking empty: "no files" must never be guessed, because the
  /// `Reconciler` removes records whose files are gone.
  public func inventory() throws -> NotesInventory {
    let names: [String]
    do {
      names = try FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))
    } catch {
      if Self.isNoSuchFile(error) { return .missing }
      throw InventoryUnreadable(underlying: error.localizedDescription)
    }
    return .listed(Set(names.compactMap(UUID.init(uuidString:))))
  }

  /// What a note directory without a database record holds (see `Reconciler`).
  public func orphanContents(id: UUID) -> OrphanContents {
    guard
      let entries = try? FileManager.default.contentsOfDirectory(
        atPath: directory(for: id).path(percentEncoded: false))
    else { return .unrecoverable }
    if entries.isEmpty { return .empty }
    // A directory (or link) named original.html is not an original.
    guard Self.entry(at: originalURL(for: id)) == .file, let meta = try? meta(id: id),
      meta.id == id
    else { return .unrecoverable }
    return .recoverable(meta)
  }

  /// Removes a note directory only if it is empty at that moment (`rmdir` refuses a
  /// directory with anything in it). Returns whether it was removed.
  public func removeEmptyDirectory(id: UUID) -> Bool {
    rmdir(directory(for: id).path(percentEncoded: false)) == 0
  }

  // MARK: - Deleting

  /// Moves the note to trash (atomic), then removes it.
  public func delete(id: UUID) throws {
    if let trashed = try moveToTrash(id: id) { removeTrashed(trashed) }
  }

  /// One atomic step: the note is either still in place or whole in the trash. Nil when it
  /// has no files.
  func moveToTrash(id: UUID) throws -> URL? {
    let fileManager = FileManager.default
    let source = directory(for: id)
    guard fileManager.fileExists(atPath: source.path(percentEncoded: false)) else { return nil }
    try fileManager.createDirectory(at: trashRoot, withIntermediateDirectories: true)
    let target = trashRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try fileManager.moveItem(at: source, to: target)
    return target
  }

  func restoreFromTrash(_ trashed: URL, id: UUID) throws {
    try FileManager.default.moveItem(at: trashed, to: directory(for: id))
  }

  /// The note is gone already; what cannot be removed now is purged at the next launch.
  func removeTrashed(_ trashed: URL) {
    try? FileManager.default.removeItem(at: trashed)
  }

  /// Removes interrupted writes and deletes.
  public func purgeTemporaryItems() throws {
    for folder in [stagingRoot, trashRoot]
    where FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  // MARK: - Private

  /// What is at a path, without following a final symbolic link.
  enum Entry: Equatable {
    case absent
    case file
    case directory
    /// A link, socket or other special file.
    case other
    /// It could not be examined (permissions, data protection, I/O).
    case unknown
  }

  static func entry(at url: URL) -> Entry {
    let attributes: [FileAttributeKey: Any]
    do {
      attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
    } catch {
      return isNoSuchFile(error) ? .absent : .unknown
    }
    switch attributes[.type] as? FileAttributeType {
    case .typeRegular?: return .file
    case .typeDirectory?: return .directory
    default: return .other
    }
  }

  static func isNoSuchFile(_ error: Error) -> Bool {
    let error = error as NSError
    if error.domain == NSCocoaErrorDomain, error.code == NSFileReadNoSuchFileError { return true }
    if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOENT) { return true }
    if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
      underlying.domain == NSPOSIXErrorDomain, underlying.code == Int(ENOENT)
    {
      return true
    }
    return false
  }

  var stagingRoot: URL { root.appending(path: ".staging", directoryHint: .isDirectory) }
  private var trashRoot: URL { root.appending(path: ".trash", directoryHint: .isDirectory) }

  static var encoder: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  static var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}

/// Makes the next `count` writes it guards fail (tests of interrupted repairs).
final class WriteFaults: @unchecked Sendable {
  private let lock = NSLock()
  private var remaining: Int

  init(_ count: Int) { remaining = count }

  /// Whether this write should fail; counts it.
  func take() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard remaining > 0 else { return false }
    remaining -= 1
    return true
  }
}
