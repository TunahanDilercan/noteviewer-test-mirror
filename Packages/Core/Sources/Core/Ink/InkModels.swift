import Foundation

/// Size in PostScript points (the working copy's page size).
public struct InkSize: Codable, Equatable, Sendable {
  public var width: Double
  public var height: Double

  public init(width: Double, height: Double) {
    self.width = width
    self.height = height
  }
}

/// A fixed-layout copy of a note that ink is drawn on (Phase 1P). HTML reflows when the
/// window or text size changes; ink stored against this copy's pages cannot drift onto
/// another paragraph. The note's original file is never touched.
public struct InkWorkingCopy: Codable, Equatable, Sendable {
  public let id: UUID
  public let noteID: UUID
  public let pageCount: Int
  public let pageSize: InkSize
  public let createdAt: Date

  public init(id: UUID, noteID: UUID, pageCount: Int, pageSize: InkSize, createdAt: Date) {
    self.id = id
    self.noteID = noteID
    self.pageCount = pageCount
    self.pageSize = pageSize
    self.createdAt = createdAt
  }

  public func pageID(_ index: Int) -> InkPageID {
    InkPageID(noteID: noteID, workingCopyID: id, pageIndex: index)
  }
}

/// Identifies one page of one working copy of one note. Ink is saved and loaded only
/// with all three, so notes with the same title (or an older copy) never mix.
public struct InkPageID: Hashable, Codable, Sendable {
  public let noteID: UUID
  public let workingCopyID: UUID
  public let pageIndex: Int

  public init(noteID: UUID, workingCopyID: UUID, pageIndex: Int) {
    self.noteID = noteID
    self.workingCopyID = workingCopyID
    self.pageIndex = pageIndex
  }
}

/// A drawing kept aside for a page (`InkStore.keepRecovered`), named
/// `<working copy>-p<page>-<milliseconds>-<id>.drawing` so it can be listed per page and
/// in order without reading it.
public struct InkRecoveredCopy: Hashable, Sendable {
  public let page: InkPageID
  public let createdAt: Date
  let fileName: String

  /// `milliseconds` since 1970; the store makes it later than the page's newest copy,
  /// so "newest" never depends on two copies kept in the same millisecond.
  init(page: InkPageID, milliseconds: Int64) {
    self.page = page
    createdAt = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    fileName =
      "\(page.workingCopyID.uuidString)-p\(page.pageIndex)-\(milliseconds)-"
      + "\(UUID().uuidString).drawing"
  }

  var milliseconds: Int64 { Int64((createdAt.timeIntervalSince1970 * 1000).rounded()) }

  /// Parses a stored name. The note id is not in the name (the store's directory is
  /// the note's own), so the caller passes it. Names from before the timestamp
  /// (`<copy>-p<page>-<id>.drawing`) sort first.
  init?(fileName: String, noteID: UUID) {
    guard fileName.hasSuffix(".drawing") else { return nil }
    let parts = fileName.dropLast(".drawing".count).split(separator: "-")
    // A UUID has 5 dash-separated parts: copy id (5) + page (1) + [time (1)] + id (5).
    guard parts.count == 12 || parts.count == 11, parts[5].hasPrefix("p"),
      let pageIndex = Int(parts[5].dropFirst()),
      let copyID = UUID(uuidString: parts[0..<5].joined(separator: "-"))
    else { return nil }
    if parts.count == 12 {
      guard let milliseconds = Int64(parts[6]) else { return nil }
      createdAt = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    } else {
      createdAt = .distantPast
    }
    page = InkPageID(noteID: noteID, workingCopyID: copyID, pageIndex: pageIndex)
    self.fileName = fileName
  }
}

/// A page's saved drawing: opaque bytes (PencilKit's data representation, stored in
/// page points so it can be edited again) and the revision they were saved as.
public struct InkPageSnapshot: Equatable, Sendable {
  public let drawing: Data
  public let revision: Int

  public init(drawing: Data, revision: Int) {
    self.drawing = drawing
    self.revision = revision
  }
}

public enum InkStoreError: Error, Equatable, Sendable {
  /// No working copy exists yet for this note.
  case noWorkingCopy
  /// The page belongs to another note or another (older) working copy.
  case wrongPage
  /// Someone saved a newer revision first; saving would erase their strokes.
  case staleRevision(current: Int)
  /// Writing failed; the last good revision is still on disk.
  case writeFailed
  /// Stored data could not be read or decoded.
  case unreadable
}

/// What `InkStore` keeps in `manifest.json`.
struct InkManifest: Codable, Equatable {
  static let currentFormat = 1

  struct Page: Codable, Equatable {
    var revision: Int
    var file: String
    /// Grows with each save, so the page written last has the highest number. 0: the
    /// page is blank (its last stroke was erased). Nil in manifests from before this was
    /// kept; the drawing itself then says whether the page is blank.
    var writtenOrder: Int?
  }

  var format: Int
  var workingCopy: InkWorkingCopy
  /// Page index (as text, for JSON) → latest saved revision.
  var pages: [String: Page]
}
