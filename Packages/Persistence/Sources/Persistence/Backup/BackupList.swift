import Core
import Foundation

/// `notes.json` in a backup: what the library knows about each note. The notes' own files
/// are next to it, in `notes/<id>/`.
struct BackupList: Codable, Equatable {
  static let fileName = "notes.json"
  static let currentFormat = 1

  struct Note: Codable, Equatable {
    var id: UUID
    var title: String
    var source: String
    var originalFilename: String?
    var createdAt: Date
    var lastOpenedAt: Date?
    var isFavorite: Bool
    var scrollPosition: Double
    var pageZoom: Double
    var folder: String?
    var deliveryID: UUID?
    var guessedEncoding: UInt?
  }

  var format = currentFormat
  var createdAt: Date
  var notes: [Note]
}

extension BackupList.Note {
  init(_ note: NoteSummary, meta: NoteMeta?) {
    self.init(
      id: note.id, title: note.title, source: note.source.rawValue,
      originalFilename: note.originalFilename, createdAt: note.createdAt,
      lastOpenedAt: note.lastOpenedAt, isFavorite: note.isFavorite,
      scrollPosition: note.scrollPosition, pageZoom: note.pageZoom, folder: note.folder,
      deliveryID: meta?.deliveryID, guessedEncoding: meta?.guessedEncoding)
  }

  /// Size, language and online content come from the file itself, as when it was added. The
  /// rest is held to what the app itself can store: a backup file can come from anyone.
  func summary(as id: UUID, _ prepared: PreparedDocument) -> NoteSummary {
    let zoom = NoteSummary.pageZoomRange
    return NoteSummary(
      id: id, title: Self.clipped(title), source: SourceKind(rawValue: source) ?? .filePicker,
      originalFilename: originalFilename.map(Self.clipped), byteSize: prepared.original.count,
      language: prepared.language, requiresNetwork: prepared.requiresNetwork, createdAt: createdAt,
      lastOpenedAt: lastOpenedAt,
      isFavorite: isFavorite, scrollPosition: min(max(scrollPosition, 0), 10_000_000),
      pageZoom: min(max(pageZoom, zoom.lowerBound), zoom.upperBound),
      folder: folder.map(Self.clipped).flatMap { $0.isEmpty ? nil : $0 })
  }

  /// A single character can be made of any number of parts.
  private static func clipped(_ text: String) -> String {
    let limit = DocumentInspector.maxTitleLength
    return String(String.UnicodeScalarView(text.prefix(limit).unicodeScalars.prefix(limit * 10)))
  }
}

/// Where a note's files are in the archive.
enum BackupPath {
  static func original(_ id: UUID) -> String { "\(folder(id))/\(NoteFileStore.originalName)" }
  static func answers(_ id: UUID) -> String { "\(folder(id))/answers" }
  static func ink(_ id: UUID, _ name: String) -> String {
    "\(folder(id))/\(NoteFileStore.inkDirectoryName)/\(name)"
  }

  /// The note's ink files in the archive, by their place in the ink folder. Only names the
  /// app itself uses: an archive must never write outside that folder.
  static func inkFiles(_ id: UUID, in names: Set<String>) -> [String] {
    let prefix = ink(id, "")
    return names.filter { $0.hasPrefix(prefix) }
      .map { String($0.dropFirst(prefix.count)) }
      .filter(isInkFile)
      .sorted()
  }

  /// `manifest.json`, `<working copy>.pdf`, a page's `.drawing`, or one in `recovered/`.
  static func isInkFile(_ path: String) -> Bool {
    path.wholeMatch(of: /(?:recovered\/)?[A-Za-z0-9_-]+\.(?:json|pdf|drawing)/) != nil
  }

  private static func folder(_ id: UUID) -> String { "notes/\(id.uuidString)" }
}
