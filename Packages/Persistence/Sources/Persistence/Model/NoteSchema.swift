import Foundation
import SwiftData

/// SwiftData schema, version 1. Every property has a default and nothing is unique, so
/// the same model can sync through CloudKit in Faz 3 (docs/13 §6).
public enum NoteSchemaV1: VersionedSchema {
  public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
  public static var models: [any PersistentModel.Type] { [NoteRecord.self] }

  @Model
  public final class NoteRecord {
    public var id: UUID = UUID()
    public var title: String = ""
    public var sourceRaw: String = SourceKind.filePicker.rawValue
    public var originalFilename: String?
    public var byteSize: Int = 0
    public var language: String?
    public var requiresNetwork: Bool = false
    public var createdAt: Date = Date.distantPast
    public var lastOpenedAt: Date?
    public var isFavorite: Bool = false
    public var scrollPosition: Double = 0
    public var pageZoom: Double = 1
    /// Added before the first release, so it stays in V1 (no migration needed yet).
    public var folder: String?
    /// Share-extension delivery this note came from; makes re-processing idempotent.
    public var deliveryID: UUID?

    public init(_ summary: NoteSummary, deliveryID: UUID?) {
      id = summary.id
      title = summary.title
      sourceRaw = summary.source.rawValue
      originalFilename = summary.originalFilename
      byteSize = summary.byteSize
      language = summary.language
      requiresNetwork = summary.requiresNetwork
      createdAt = summary.createdAt
      lastOpenedAt = summary.lastOpenedAt
      isFavorite = summary.isFavorite
      scrollPosition = summary.scrollPosition
      pageZoom = summary.pageZoom
      folder = summary.folder
      self.deliveryID = deliveryID
    }

    var summary: NoteSummary {
      NoteSummary(
        id: id,
        title: title,
        source: SourceKind(rawValue: sourceRaw) ?? .filePicker,
        originalFilename: originalFilename,
        byteSize: byteSize,
        language: language,
        requiresNetwork: requiresNetwork,
        createdAt: createdAt,
        lastOpenedAt: lastOpenedAt,
        isFavorite: isFavorite,
        scrollPosition: scrollPosition,
        pageZoom: pageZoom,
        folder: folder
      )
    }

    func apply(_ change: NoteChange) {
      let updated = summary.applying(change)
      title = updated.title
      lastOpenedAt = updated.lastOpenedAt
      isFavorite = updated.isFavorite
      scrollPosition = updated.scrollPosition
      pageZoom = updated.pageZoom
      folder = updated.folder
    }
  }
}

public typealias NoteRecord = NoteSchemaV1.NoteRecord

/// Migration plan. Add `NoteSchemaV2` and a stage here; never edit V1 in place.
public enum NoteMigrationPlan: SchemaMigrationPlan {
  public static var schemas: [any VersionedSchema.Type] { [NoteSchemaV1.self] }
  public static var stages: [MigrationStage] { [] }
}

extension ModelContainer {
  /// The app's store. `inMemory` is for tests and previews, `url` for tests that need a
  /// real store in a place of their own.
  public static func notes(inMemory: Bool = false, at url: URL? = nil) throws -> ModelContainer {
    let schema = Schema(versionedSchema: NoteSchemaV1.self)
    let configuration =
      url.map { ModelConfiguration(schema: schema, url: $0) }
      ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
    return try ModelContainer(
      for: schema, migrationPlan: NoteMigrationPlan.self, configurations: [configuration])
  }
}
