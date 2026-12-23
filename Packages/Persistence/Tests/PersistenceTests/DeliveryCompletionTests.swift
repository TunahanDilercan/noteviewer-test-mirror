import Foundation
import Testing

@testable import Persistence

/// A shared attachment stays in the inbox (`.ready`) until it is bound to the right
/// library record and that note can be read (its render copy exists). The original and
/// the ink already on disk never change. Runs the launch order of the app: `Reconciler`,
/// then `InboxProcessor`. No SwiftData, so this runs anywhere.
@Suite("A share delivery is done only when its note is readable")
struct DeliveryCompletionTests {
  let temp = TemporaryDirectory()
  var inbox: InboxService { InboxService(root: temp.url.appending(path: "Inbox")) }

  static let page = Data(Samples.quiz.utf8)
  static let otherPage = Data("<!DOCTYPE html><html><body>başka not</body></html>".utf8)
  static let ink = Data([0x70, 0x6B, 0x00, 0xFF, 0x42, 0x13])

  private func store(failingRenderWrites count: Int = 0) -> NoteFileStore {
    NoteFileStore(
      root: temp.url.appending(path: "Notes"),
      renderWriteFaults: count > 0 ? WriteFaults(count) : nil)
  }

  /// Delivers `page` and leaves the note directory of an earlier attempt: valid
  /// metadata for this note and delivery, the given original, ink, and no render copy.
  private func deliveredWithoutRender(original: Data, files: NoteFileStore) throws -> UUID {
    let id = try inbox.deliver(Self.page, kind: .file, filename: "ders.html")
    let ink = files.inkDirectory(for: id)
    try FileManager.default.createDirectory(at: ink, withIntermediateDirectories: true)
    try Self.ink.write(to: ink.appending(path: "page-1.drawing"))
    try original.write(to: files.originalURL(for: id))
    let summary = NoteSummary(id: id, title: "Mitoz", source: .shareExtension, byteSize: 1)
    try JSONEncoder.iso8601.encode(NoteMeta(summary, deliveryID: id))
      .write(to: files.directory(for: id).appending(path: NoteFileStore.metaName))
    return id
  }

  private func isReady(_ id: UUID) -> Bool {
    let folder = inbox.root.appending(path: id.uuidString + InboxService.readySuffix)
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(
      atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory)
      && isDirectory.boolValue
  }

  /// Every file under a note directory, by relative path.
  private func snapshot(_ id: UUID, in files: NoteFileStore) -> [String: Data] {
    let directory = files.directory(for: id)
    var result: [String: Data] = [:]
    let walker = FileManager.default.enumerator(atPath: directory.path(percentEncoded: false))
    while let path = walker?.nextObject() as? String {
      if let data = try? Data(contentsOf: directory.appending(path: path)) { result[path] = data }
    }
    return result
  }

  private func isReadable(_ id: UUID, in files: NoteFileStore) -> Bool {
    guard let render = try? String(contentsOf: files.renderURL(for: id), encoding: .utf8) else {
      return false
    }
    return render.contains("Content-Security-Policy")
  }

  private func launch(
    _ repository: any NoteRepository, _ files: NoteFileStore, importer: ImportService? = nil
  ) async -> InboxResult {
    _ = try? await Reconciler(repository: repository, files: files).run()
    let importer = importer ?? ImportService(repository: repository, files: files)
    return await InboxProcessor(inbox: inbox, importer: importer).process(fallbackEncodings: [])
  }

  // MARK: - 1. Valid metadata, different original

  @Test("Valid metadata for this delivery but a different original: waits, nothing written")
  func validMetadataDifferentOriginalWaits() async throws {
    let files = store()
    let id = try deliveredWithoutRender(original: Self.otherPage, files: files)
    let before = snapshot(id, in: files)
    let repository = InMemoryNoteRepository()
    let processor = InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files))

    for _ in 1...2 {
      let result = await processor.process(fallbackEncodings: [])
      #expect(result.retryLater == 1 && result.imported.isEmpty)
    }

    #expect(isReady(id), "the attachment waits in .ready")
    #expect(await repository.allIDs().isEmpty, "no record")
    #expect(snapshot(id, in: files) == before, "not a byte changed, no render copy written")
  }

  // MARK: - 2. The delivery id belongs to another record

  @Test(
    "The delivery's UUID is another record's: that record and its files stay, the delivery waits",
    arguments: [false, true])
  func deliveryIDOfAnotherRecord(otherHasFiles: Bool) async throws {
    let files = store()
    let id = try inbox.deliver(Self.page, kind: .file, filename: "ders.html")
    let other = NoteSummary(id: id, title: "Başka not", source: .paste, byteSize: 1)
    let repository = InMemoryNoteRepository()
    await repository.insert(other, deliveryID: UUID())
    if otherHasFiles {
      try files.create(
        id: id, original: Self.otherPage, render: "r", meta: NoteMeta(other, deliveryID: nil))
    }
    let before = snapshot(id, in: files)
    let processor = InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files))

    let result = await processor.process(fallbackEncodings: [])

    #expect(result.retryLater == 1 && result.imported.isEmpty)
    #expect(isReady(id))
    #expect(await repository.allNotes() == [other], "the other record is unchanged")
    #expect(snapshot(id, in: files) == before, "its files are unchanged (or still absent)")
  }

  // MARK: - 3. Launch order with a missing render copy

  @Test("Launch: matching original, no render copy → one readable note, then .ready goes")
  func launchCompletesRenderBeforeDone() async throws {
    let files = store()
    let id = try deliveredWithoutRender(original: Self.page, files: files)
    let repository = InMemoryNoteRepository()

    let result = await launch(repository, files)

    #expect(isReadable(id, in: files), "the render copy exists and is sandboxed")
    #expect(result.imported.map(\.id) == [id], "bound to its own note")
    #expect(await repository.allIDs() == [id], "one note")
    #expect(!isReady(id), "removed once the note is readable")
    #expect(try files.original(id: id) == Self.page)
    #expect(snapshot(id, in: files)["ink/page-1.drawing"] == Self.ink)
  }

  @Test("Launch: writing the render copy fails → .ready waits; the next launch makes one note")
  func renderWriteFailureWaitsThenCompletes() async throws {
    let failing = store(failingRenderWrites: 2)  // the Reconciler's and the import's write
    let id = try deliveredWithoutRender(original: Self.page, files: failing)
    let repository = InMemoryNoteRepository()

    let first = await launch(repository, failing)

    #expect(first.retryLater == 1)
    #expect(isReady(id), "the attachment waits")
    #expect(await repository.allIDs().isEmpty, "no unreadable note in the library")
    #expect(
      !FileManager.default.fileExists(
        atPath: failing.renderURL(for: id).path(percentEncoded: false)))
    #expect(snapshot(id, in: failing)["ink/page-1.drawing"] == Self.ink)

    let files = store()
    _ = await launch(repository, files)

    #expect(isReadable(id, in: files))
    #expect(await repository.allIDs() == [id], "exactly one note")
    #expect(!isReady(id))
    #expect(try files.original(id: id) == Self.page)
    #expect(snapshot(id, in: files)["ink/page-1.drawing"] == Self.ink)
  }

  @Test("Launch with a conflicting original: the note on disk is kept as it is, .ready waits")
  func launchWithConflictingOriginalWaits() async throws {
    let files = store()
    let id = try deliveredWithoutRender(original: Self.otherPage, files: files)
    let repository = InMemoryNoteRepository()

    for _ in 1...2 {
      let result = await launch(repository, files)
      #expect(result.retryLater == 1 && result.imported.isEmpty)
    }

    #expect(isReady(id), "the attachment is not bound to a note with other bytes")
    #expect(try files.original(id: id) == Self.otherPage, "the original on disk is untouched")
    #expect(snapshot(id, in: files)["ink/page-1.drawing"] == Self.ink)
    #expect(await repository.allIDs().count <= 1, "never a second note")
  }

  @Test("Two windows process the same stuck delivery together: one readable note")
  func twoWindowsMakeOneNote() async throws {
    let files = store()
    let id = try deliveredWithoutRender(original: Self.page, files: files)
    let repository = InMemoryNoteRepository()
    let importer = ImportService(repository: repository, files: files)

    async let first = InboxProcessor(inbox: inbox, importer: importer)
      .process(fallbackEncodings: [])
    async let second = InboxProcessor(inbox: inbox, importer: importer)
      .process(fallbackEncodings: [])
    _ = await (first, second)

    #expect(await repository.allIDs() == [id], "exactly one note")
    #expect(isReadable(id, in: files))
    #expect(!isReady(id))
    #expect(try files.original(id: id) == Self.page)
    #expect(snapshot(id, in: files)["ink/page-1.drawing"] == Self.ink)
  }
}
