import Foundation
import Testing

@testable import Persistence

/// Launch repair never deletes a student's original or ink it cannot account for, and
/// never drops records when the notes folder cannot be listed. No SwiftData here, so
/// this suite also runs where only Foundation exists; the SwiftData variant of the
/// restore is in `StorageTests`.
@Suite("Reconciler keeps what it cannot account for")
struct ReconcilerSafetyTests {
  let temp = TemporaryDirectory()
  var files: NoteFileStore { NoteFileStore(root: temp.url.appending(path: "Notes")) }

  static let original = Data("<!DOCTYPE html><html><body>Hücre bölünmesi notum</body></html>".utf8)
  static let ink = Data([0x70, 0x6B, 0x00, 0xFF, 0x10, 0x20, 0x30])

  /// How the `meta.json` of a note directory without a record is damaged.
  enum Damage: String, CaseIterable, Sendable {
    case missing, corrupt, unreadable, foreignID, noOriginal
  }

  private func summary(_ id: UUID) -> NoteSummary {
    NoteSummary(
      id: id, title: "Mitoz", source: .shareExtension, byteSize: Self.original.count,
      createdAt: Date(timeIntervalSince1970: 1_000))
  }

  private func meta(_ id: UUID) -> NoteMeta { NoteMeta(summary(id), deliveryID: id) }

  /// A note directory with an original, a page of ink and a damaged `meta.json`.
  private func damagedNote(_ damage: Damage) throws -> UUID {
    let id = UUID()
    let directory = files.directory(for: id)
    let ink = files.inkDirectory(for: id)
    try FileManager.default.createDirectory(at: ink, withIntermediateDirectories: true)
    try Self.ink.write(to: ink.appending(path: "page-1.drawing"))
    if damage != .noOriginal { try Self.original.write(to: files.originalURL(for: id)) }
    let metaURL = directory.appending(path: NoteFileStore.metaName)
    switch damage {
    case .missing:
      break
    case .corrupt:
      try Data("{\"id\": \"not-a-uuid\", \"title\":".utf8).write(to: metaURL)
    case .unreadable:
      // A directory where the file should be: present, but cannot be read as a file.
      try FileManager.default.createDirectory(at: metaURL, withIntermediateDirectories: true)
    case .foreignID:
      try JSONEncoder.iso8601.encode(meta(UUID())).write(to: metaURL)
    case .noOriginal:
      try JSONEncoder.iso8601.encode(meta(id)).write(to: metaURL)
    }
    return id
  }

  private func bytesAreUntouched(_ id: UUID, damage: Damage) throws {
    let inkFile = files.inkDirectory(for: id).appending(path: "page-1.drawing")
    #expect(try Data(contentsOf: inkFile) == Self.ink, "ink of \(damage)")
    if damage != .noOriginal {
      #expect(try files.original(id: id) == Self.original, "original of \(damage)")
    }
  }

  @Test("Damaged or missing metadata: two launches keep the original and the ink byte for byte")
  func damagedMetadataIsKept() async throws {
    let repository = InMemoryNoteRepository()
    var ids: [Damage: UUID] = [:]
    for damage in Damage.allCases { ids[damage] = try damagedNote(damage) }
    let reconciler = Reconciler(repository: repository, files: files)

    for launch in 1...2 {
      let report = try await reconciler.run()
      #expect(
        report == ReconcileReport(keptUnrecoverable: Damage.allCases.count), "launch \(launch)")
      #expect(await repository.allIDs().isEmpty, "no record under a foreign or made-up id")
      #expect(try files.storedIDs() == Set(ids.values), "every directory is still there")
      for (damage, id) in ids { try bytesAreUntouched(id, damage: damage) }
    }
  }

  @Test("Valid metadata put back: the same note and delivery id come back, once")
  func validMetadataRestoresOnce() async throws {
    let repository = InMemoryNoteRepository()
    let id = try damagedNote(.corrupt)
    let reconciler = Reconciler(repository: repository, files: files)
    #expect(try await reconciler.run() == ReconcileReport(keptUnrecoverable: 1))

    try JSONEncoder.iso8601.encode(meta(id))
      .write(to: files.directory(for: id).appending(path: NoteFileStore.metaName))

    #expect(try await reconciler.run() == ReconcileReport(recovered: 1))
    #expect(try await reconciler.run() == ReconcileReport(), "nothing left to do")
    #expect(await repository.allIDs() == [id], "one record")
    #expect(await repository.note(deliveryID: id)?.id == id, "with its delivery id")
    try bytesAreUntouched(id, damage: .corrupt)
  }

  @Test("Only a directory that was listed and found empty is removed")
  func onlyEmptyDirectoriesAreRemoved() async throws {
    let repository = InMemoryNoteRepository()
    let empty = UUID()
    try FileManager.default.createDirectory(
      at: files.directory(for: empty), withIntermediateDirectories: true)
    let kept = try damagedNote(.missing)

    let report = try await Reconciler(repository: repository, files: files).run()

    #expect(report == ReconcileReport(removedFiles: 1, keptUnrecoverable: 1))
    #expect(try files.storedIDs() == [kept])
  }

  @Test("Notes folder cannot be listed: every record is kept and nothing is removed")
  func unreadableInventoryKeepsRecords() async throws {
    let notes = [summary(UUID()), summary(UUID())]
    let repository = InMemoryNoteRepository(notes)
    // A file where the notes folder should be: it exists, but cannot be listed.
    try Data("x".utf8).write(to: files.root)

    #expect(throws: InventoryUnreadable.self) { try files.storedIDs() }
    await #expect(throws: ReconcileError.inventoryUnreadable) {
      try await Reconciler(repository: repository, files: files).run()
    }
    #expect(await repository.allIDs() == Set(notes.map(\.id)))
  }

  @Test("Records but no notes folder at all: the records are kept")
  func missingFolderWithRecordsKeepsRecords() async throws {
    let note = summary(UUID())
    let repository = InMemoryNoteRepository([note])

    await #expect(throws: ReconcileError.notesFolderMissing) {
      try await Reconciler(repository: repository, files: files).run()
    }
    #expect(await repository.allIDs() == [note.id])
  }

  @Test("No folder and no records (first launch) is fine; a missing note folder is a delete")
  func firstLaunchAndUnfinishedDelete() async throws {
    #expect(
      try await Reconciler(repository: InMemoryNoteRepository(), files: files).run() == .init())

    let kept = summary(UUID())
    let deleted = summary(UUID())
    let repository = InMemoryNoteRepository([kept, deleted])
    try files.create(id: kept.id, original: Self.original, render: "r", meta: meta(kept.id))

    let report = try await Reconciler(repository: repository, files: files).run()

    #expect(report == ReconcileReport(removedRecords: 1))
    #expect(await repository.allIDs() == [kept.id])
  }
}

extension JSONEncoder {
  /// The encoding `NoteFileStore` writes `meta.json` with.
  static var iso8601: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return encoder
  }
}
