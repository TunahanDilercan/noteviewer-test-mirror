import Foundation
import SwiftData
import Testing

@testable import Persistence

@Suite("Files, inbox, reconciliation and SwiftData")
struct StorageTests {
  let temp = TemporaryDirectory()

  private func note(_ title: String, openedAt: Date? = nil) -> NoteSummary {
    NoteSummary(
      title: title, source: .filePicker, byteSize: 10,
      createdAt: Date(timeIntervalSince1970: 1_000), lastOpenedAt: openedAt)
  }

  @Test("File store creates complete directories and deletes them without leftovers")
  func fileStore() throws {
    let store = NoteFileStore(root: temp.url)
    let summary = note("A")
    try store.create(
      id: summary.id, original: Data("o".utf8), render: "r",
      meta: NoteMeta(summary, deliveryID: nil))
    #expect(try store.storedIDs() == [summary.id])
    #expect(store.isComplete(id: summary.id))
    #expect(try store.meta(id: summary.id).title == "A")

    try store.delete(id: summary.id)
    try store.purgeTemporaryItems()
    #expect(try store.storedIDs().isEmpty)
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: temp.url.path())
    #expect(leftovers.isEmpty)
  }

  @Test("A lost render copy is rebuilt from the original, which stays untouched")
  func regenerateRender() throws {
    let store = NoteFileStore(root: temp.url)
    let summary = note("Quiz")
    let original = Data(Samples.quiz.utf8)
    try store.create(
      id: summary.id, original: original, render: "stale",
      meta: NoteMeta(summary, deliveryID: nil))
    try FileManager.default.removeItem(at: store.renderURL(for: summary.id))

    try store.regenerateRender(id: summary.id, fallbackEncodings: [.windowsCP1252])

    let render = try String(contentsOf: store.renderURL(for: summary.id), encoding: .utf8)
    #expect(render.contains("Content-Security-Policy"))
    #expect(render.contains("Mitoz"))
    #expect(try store.original(id: summary.id) == original)
  }

  @Test("A render copy from an older app version is stale; regenerating makes it current")
  func staleRenderIsDetected() throws {
    let store = NoteFileStore(root: temp.url)
    let summary = note("Quiz")
    let original = Data(Samples.quiz.utf8)
    let olderRender = "<!DOCTYPE html><meta charset=\"utf-8\"><p>Mitoz</p>"
    try store.create(
      id: summary.id, original: original, render: olderRender,
      meta: NoteMeta(summary, deliveryID: nil))
    #expect(store.isRenderStale(id: summary.id))

    try store.regenerateRender(id: summary.id, fallbackEncodings: [.windowsCP1252])
    #expect(!store.isRenderStale(id: summary.id))
    #expect(try store.original(id: summary.id) == original, "the original is never touched")

    try FileManager.default.removeItem(at: store.renderURL(for: summary.id))
    #expect(!store.isRenderStale(id: summary.id), "a missing copy is a load failure instead")
  }

  @Test("Ink lives in the note's own directory and is deleted with the note")
  func inkFollowsTheNote() throws {
    let store = NoteFileStore(root: temp.url)
    let first = note("Same Title")
    let second = note("Same Title")
    for summary in [first, second] {
      try store.create(
        id: summary.id, original: Data("o".utf8), render: "r",
        meta: NoteMeta(summary, deliveryID: nil))
    }
    #expect(store.inkDirectory(for: first.id) != store.inkDirectory(for: second.id))
    #expect(
      store.inkDirectory(for: first.id).deletingLastPathComponent().standardizedFileURL
        == store.directory(for: first.id).standardizedFileURL)

    let ink = store.inkDirectory(for: first.id)
    try FileManager.default.createDirectory(at: ink, withIntermediateDirectories: true)
    try Data("m".utf8).write(to: ink.appending(path: "manifest.json"))
    #expect(store.isComplete(id: first.id), "ink does not change what a complete note is")

    try store.delete(id: first.id)
    #expect(!FileManager.default.fileExists(atPath: ink.path(percentEncoded: false)))
    #expect(try store.storedIDs() == [second.id])
  }

  @Test("Inbox publishes only complete deliveries, oldest first")
  func inbox() throws {
    let inbox = InboxService(root: temp.url)
    let older = try inbox.deliver(
      Data("1".utf8), kind: .file, filename: "a.html", now: Date(timeIntervalSince1970: 1))
    let newer = try inbox.deliver(
      Data("2".utf8), kind: .text, filename: nil, now: Date(timeIntervalSince1970: 2))
    try FileManager.default.createDirectory(
      at: temp.url.appending(path: "\(UUID().uuidString).partial"),
      withIntermediateDirectories: true)

    let ready = try inbox.readyDeliveries()
    #expect(ready.map(\.id) == [older, newer])
    #expect(try ready[0].payload() == Data("1".utf8))
    #expect(ready[0].info.filename == "a.html")

    try inbox.remove(older)
    #expect(try inbox.readyDeliveries().map(\.id) == [newer])
  }

  @Test("Reconciler restores unfinished imports and drops unfinished deletes")
  func reconciler() async throws {
    let store = NoteFileStore(root: temp.url)
    let repository = InMemoryNoteRepository()

    let orphan = note("Orphan")
    try store.create(
      id: orphan.id, original: Data("o".utf8), render: "r", meta: NoteMeta(orphan, deliveryID: nil))
    let dangling = note("Dangling")
    await repository.insert(dangling, deliveryID: nil)
    let broken = UUID()
    try FileManager.default.createDirectory(
      at: store.directory(for: broken), withIntermediateDirectories: true)

    let report = try await Reconciler(repository: repository, files: store).run()

    #expect(report == ReconcileReport(recovered: 1, removedFiles: 1, removedRecords: 1))
    #expect(await repository.allIDs() == [orphan.id])
    #expect(try store.storedIDs() == [orphan.id])
  }

  @Test("SwiftData repository orders by recency and applies changes")
  func swiftData() async throws {
    let repository = SwiftDataNoteRepository(modelContainer: try TestStores.notes())
    let old = note("Old")
    let recent = note("Recent", openedAt: Date(timeIntervalSince1970: 5_000))
    let delivery = UUID()
    try await repository.insert(old, deliveryID: nil)
    try await repository.insert(recent, deliveryID: delivery)

    #expect(try await repository.allNotes().map(\.title) == ["Recent", "Old"])
    #expect(try await repository.note(deliveryID: delivery)?.id == recent.id)

    try await repository.update(id: old.id, .opened(at: Date(timeIntervalSince1970: 9_000)))
    try await repository.update(id: old.id, .favorite(true))
    try await repository.update(id: old.id, .folder("Biology"))
    #expect(try await repository.allNotes().first?.title == "Old")
    #expect(try await repository.note(id: old.id)?.isFavorite == true)
    #expect(try await repository.note(id: old.id)?.folder == "Biology")

    try await repository.delete(id: recent.id)
    #expect(try await repository.allIDs() == [old.id])
  }

  @Test("SwiftData: damaged metadata is kept; put back, the same note and delivery return once")
  func swiftDataRestoresOnce() async throws {
    let store = NoteFileStore(root: temp.url.appending(path: "Notes"))
    let repository = SwiftDataNoteRepository(modelContainer: try TestStores.notes())
    let id = UUID()
    let original = Data("<!DOCTYPE html><html><body>Notum</body></html>".utf8)
    try store.create(
      id: id, original: original, render: "r",
      meta: NoteMeta(
        NoteSummary(id: id, title: "Mitoz", source: .shareExtension, byteSize: original.count),
        deliveryID: id))
    let metaURL = store.directory(for: id).appending(path: NoteFileStore.metaName)
    let valid = try Data(contentsOf: metaURL)
    try Data("{".utf8).write(to: metaURL)
    let reconciler = Reconciler(repository: repository, files: store)

    #expect(try await reconciler.run() == ReconcileReport(keptUnrecoverable: 1))
    #expect(try await reconciler.run() == ReconcileReport(keptUnrecoverable: 1))
    #expect(try await repository.allIDs().isEmpty)
    #expect(try store.original(id: id) == original)

    try valid.write(to: metaURL)
    #expect(try await reconciler.run() == ReconcileReport(recovered: 1))
    #expect(try await reconciler.run() == ReconcileReport())
    #expect(try await repository.allIDs() == [id])
    #expect(try await repository.note(deliveryID: id)?.id == id)
    #expect(try store.original(id: id) == original)
  }
}
