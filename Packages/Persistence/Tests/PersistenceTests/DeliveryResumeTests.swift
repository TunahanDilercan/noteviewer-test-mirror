import Foundation
import Testing

@testable import Persistence

/// A delivery from the share extension whose note files were left by an interrupted
/// attempt is picked up again only when they are shown to be its own; the original,
/// the ink and the delivery are never lost. No SwiftData, so this runs anywhere.
@Suite("Resuming a stuck share delivery")
struct DeliveryResumeTests {
  let temp = TemporaryDirectory()
  var files: NoteFileStore { NoteFileStore(root: temp.url.appending(path: "Notes")) }
  var inbox: InboxService { InboxService(root: temp.url.appending(path: "Inbox")) }

  static let page = Data(Samples.quiz.utf8)
  static let ink = Data([0x70, 0x6B, 0x00, 0xFF, 0x42])
  static let damagedMeta = Data("{\"id\": \"8D1\", \"title\": \"Mit".utf8)

  /// A repository whose delivery lookup fails the first `failures` times.
  actor FlakyLookup: NoteRepository {
    struct Failure: Error {}
    let base = InMemoryNoteRepository()
    var failures: Int

    init(failures: Int) { self.failures = failures }

    func allNotes() async throws -> [NoteSummary] { await base.allNotes() }
    func note(id: UUID) async throws -> NoteSummary? { await base.note(id: id) }
    func note(deliveryID: UUID) async throws -> NoteSummary? {
      if failures > 0 {
        failures -= 1
        throw Failure()
      }
      return await base.note(deliveryID: deliveryID)
    }
    func allIDs() async throws -> Set<UUID> { await base.allIDs() }
    func insert(_ note: NoteSummary, deliveryID: UUID?) async throws {
      await base.insert(note, deliveryID: deliveryID)
    }
    func update(id: UUID, _ change: NoteChange) async throws {
      try await base.update(id: id, change)
    }
    func delete(id: UUID) async throws { await base.delete(id: id) }
  }

  /// How the earlier attempt's directory looks.
  enum Leftover {
    case damagedMeta, missingMeta, differentOriginal, foreignDelivery, originalIsDirectory
    case metaIsDirectory
  }

  /// Delivers the page and leaves the note directory of an interrupted attempt, with a
  /// page of ink in it. Returns the delivery id (= the note id).
  private func stuckDelivery(_ leftover: Leftover) throws -> UUID {
    let id = try inbox.deliver(Self.page, kind: .file, filename: "ders.html")
    let directory = files.directory(for: id)
    let ink = files.inkDirectory(for: id)
    try FileManager.default.createDirectory(at: ink, withIntermediateDirectories: true)
    try Self.ink.write(to: ink.appending(path: "page-1.drawing"))
    let original = files.originalURL(for: id)
    let meta = directory.appending(path: NoteFileStore.metaName)
    let summary = NoteSummary(id: id, title: "Mitoz", source: .shareExtension, byteSize: 1)
    switch leftover {
    case .originalIsDirectory:
      try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
    case .differentOriginal:
      try Data("<!DOCTYPE html><html><body>başka</body></html>".utf8).write(to: original)
    default:
      try Self.page.write(to: original)
    }
    switch leftover {
    case .damagedMeta, .differentOriginal:
      try Self.damagedMeta.write(to: meta)
    case .missingMeta:
      break
    case .foreignDelivery:
      try JSONEncoder.iso8601.encode(NoteMeta(summary, deliveryID: UUID())).write(to: meta)
    case .originalIsDirectory:
      try JSONEncoder.iso8601.encode(NoteMeta(summary, deliveryID: id)).write(to: meta)
    case .metaIsDirectory:
      try FileManager.default.createDirectory(at: meta, withIntermediateDirectories: true)
    }
    return id
  }

  private func snapshot(_ id: UUID) throws -> [String: Data] {
    let directory = files.directory(for: id)
    var result: [String: Data] = [:]
    let walker = FileManager.default.enumerator(atPath: directory.path(percentEncoded: false))
    while let path = walker?.nextObject() as? String {
      if let data = try? Data(contentsOf: directory.appending(path: path)) { result[path] = data }
    }
    return result
  }

  private func inkIsUntouched(_ id: UUID) throws {
    let page = files.inkDirectory(for: id).appending(path: "page-1.drawing")
    #expect(try Data(contentsOf: page) == Self.ink)
  }

  @Test(
    "Damaged or missing metadata, same bytes: one note, original and ink unchanged, twice",
    arguments: [Leftover.damagedMeta, .missingMeta])
  func sameBytesAreRepairedOnce(leftover: Leftover) async throws {
    let id = try stuckDelivery(leftover)
    let repository = InMemoryNoteRepository()
    let importer = ImportService(repository: repository, files: files)
    let processor = InboxProcessor(inbox: inbox, importer: importer)

    let first = await processor.process(fallbackEncodings: [])
    let second = await processor.process(fallbackEncodings: [])

    #expect(first.imported.map(\.id) == [id])
    #expect(second.imported.isEmpty && second.retryLater == 0)
    #expect(try inbox.readyDeliveries().isEmpty, "removed once the record exists")
    #expect(await repository.allIDs() == [id], "exactly one note")
    #expect(await repository.note(deliveryID: id)?.id == id)
    #expect(try files.original(id: id) == Self.page)
    try inkIsUntouched(id)
    #expect(try files.meta(id: id).deliveryID == id, "metadata rebuilt")
    let kept = try snapshot(id).filter { $0.key.hasPrefix("meta.json.damaged-") }
    #expect(
      Array(kept.values) == (leftover == .damagedMeta ? [Self.damagedMeta] : []),
      "damaged metadata kept first")
    #expect(try files.storedIDs() == [id])
    // A third, direct attempt still gives the same note.
    let again = ImportRequest(
      payload: .file(Self.page, filename: "ders.html"), source: .shareExtension, deliveryID: id)
    #expect(try await importer.importNote(again).id == id)
    #expect(await repository.allIDs() == [id])
  }

  @Test(
    "Different bytes, a foreign delivery, original.html as a directory, unreadable metadata: kept",
    arguments: [
      (Leftover.differentOriginal, DeliveryFolder.KeptReason.differentOriginal),
      (.foreignDelivery, .foreignMetadata), (.originalIsDirectory, .noOriginal),
      (.metaIsDirectory, .unreadable),
    ])
  func unprovenFoldersAreKept(leftover: Leftover, reason: DeliveryFolder.KeptReason) async throws {
    let id = try stuckDelivery(leftover)
    let before = try snapshot(id)
    let repository = InMemoryNoteRepository()
    let processor = InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files))

    for _ in 1...2 {
      let result = await processor.process(fallbackEncodings: [])
      #expect(result.retryLater == 1 && result.imported.isEmpty)
    }

    #expect(try inbox.readyDeliveries().map(\.id) == [id], "the delivery waits")
    #expect(await repository.allIDs().isEmpty, "no ghost record")
    #expect(try snapshot(id) == before, "not a byte changed, nothing added")
    try inkIsUntouched(id)
    let fresh = NoteSummary(id: id, title: "x", source: .shareExtension, byteSize: 1)
    #expect(
      try files.resumeDelivery(
        id: id, deliveryID: id, original: Self.page, matchOriginal: true,
        fallbackEncodings: [], fresh: fresh)
        == .kept(reason))
  }

  @Test("The delivery lookup fails: the delivery waits, nothing is written; then one note")
  func lookupFailureWaits() async throws {
    let id = try inbox.deliver(Self.page, kind: .file, filename: "ders.html")
    let repository = FlakyLookup(failures: 1)
    let processor = InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files))

    let first = await processor.process(fallbackEncodings: [])
    #expect(first.retryLater == 1)
    #expect(try inbox.readyDeliveries().map(\.id) == [id])
    #expect(try files.storedIDs().isEmpty, "no files before the lookup answered")

    let second = await processor.process(fallbackEncodings: [])
    #expect(second.imported.map(\.id) == [id])
    #expect(try await repository.allIDs() == [id])
    #expect(try inbox.readyDeliveries().isEmpty)
  }

  @Test("A delivery saved by an older version under another note id returns that note")
  func olderNoteIDIsFound() async throws {
    let id = try inbox.deliver(Self.page, kind: .file, filename: "ders.html")
    let older = NoteSummary(title: "Older", source: .shareExtension, byteSize: 1)
    let repository = InMemoryNoteRepository()
    await repository.insert(older, deliveryID: id)
    try files.create(
      id: older.id, original: Self.page, render: "r", meta: NoteMeta(older, deliveryID: id))
    let processor = InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files))

    let result = await processor.process(fallbackEncodings: [])

    #expect(result.imported.map(\.id) == [older.id])
    #expect(await repository.allIDs() == [older.id], "no second note")
    #expect(try files.storedIDs() == [older.id], "no files written under the delivery id")
  }

  @Test("Launch repair: original.html as a directory is no original; folder and ink kept")
  func reconcilerRejectsDirectoryOriginal() async throws {
    let id = try stuckDelivery(.originalIsDirectory)
    let before = try snapshot(id)
    let repository = InMemoryNoteRepository()

    let report = try await Reconciler(repository: repository, files: files).run()

    #expect(report == ReconcileReport(keptUnrecoverable: 1))
    #expect(await repository.allIDs().isEmpty, "no ghost library entry")
    #expect(try snapshot(id) == before)
    try inkIsUntouched(id)
  }
}
