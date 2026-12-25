import Foundation

/// How a note entered the library. Stored as a raw string; never shown as text.
public enum SourceKind: String, Codable, Sendable, CaseIterable {
  /// "Open in" from WhatsApp, Mail, Files… (document handoff to the app).
  case openIn
  /// The in-app file picker.
  case filePicker
  /// The share extension.
  case shareExtension
  /// Pasted HTML text.
  case paste
  /// The bundled sample note.
  case sample
}

/// A value snapshot of a note for the UI and services. Safe to pass across actors.
public struct NoteSummary: Identifiable, Hashable, Sendable {
  public static let pageZoomRange = 0.5...3.0

  public let id: UUID
  /// Empty when the document has no title and no usable file name; the UI shows a
  /// localized "Untitled" instead.
  public var title: String
  public var source: SourceKind
  public var originalFilename: String?
  public var byteSize: Int
  public var language: String?
  public var requiresNetwork: Bool
  public var createdAt: Date
  public var lastOpenedAt: Date?
  public var isFavorite: Bool
  public var scrollPosition: Double
  public var pageZoom: Double
  /// User-chosen folder (a subject such as "Biology"); `nil` means unfiled.
  public var folder: String?

  public init(
    id: UUID = UUID(),
    title: String,
    source: SourceKind,
    originalFilename: String? = nil,
    byteSize: Int,
    language: String? = nil,
    requiresNetwork: Bool = false,
    createdAt: Date = .now,
    lastOpenedAt: Date? = nil,
    isFavorite: Bool = false,
    scrollPosition: Double = 0,
    pageZoom: Double = 1,
    folder: String? = nil
  ) {
    self.id = id
    self.title = title
    self.source = source
    self.originalFilename = originalFilename
    self.byteSize = byteSize
    self.language = language
    self.requiresNetwork = requiresNetwork
    self.createdAt = createdAt
    self.lastOpenedAt = lastOpenedAt
    self.isFavorite = isFavorite
    self.scrollPosition = scrollPosition
    self.pageZoom = pageZoom
    self.folder = folder
  }

  /// Library order: most recently opened (or added) first.
  public var recency: Date { lastOpenedAt ?? createdAt }
}

/// A single change to a stored note.
public enum NoteChange: Sendable, Equatable {
  case opened(at: Date)
  case favorite(Bool)
  case readingState(scrollPosition: Double, pageZoom: Double)
  case title(String)
  /// Moves the note into a folder, or out of any folder with `nil`.
  case folder(String?, limit: Int? = nil)
}

extension NoteSummary {
  /// Returns a copy with `change` applied.
  public func applying(_ change: NoteChange) -> NoteSummary {
    var copy = self
    switch change {
    case .opened(let date): copy.lastOpenedAt = date
    case .favorite(let value): copy.isFavorite = value
    case .readingState(let scroll, let zoom):
      copy.scrollPosition = scroll
      copy.pageZoom = zoom
    case .title(let title): copy.title = title
    case .folder(let name, _): copy.folder = name
    }
    return copy
  }
}
