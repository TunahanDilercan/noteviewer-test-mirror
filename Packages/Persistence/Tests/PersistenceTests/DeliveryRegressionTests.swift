import Core
import Foundation
import SwiftData
import Testing

@testable import Persistence

/// A one-shot signal: `wait()` suspends until `open()` (tests order work without sleeps).
actor Gate {
  private var isOpen = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    guard !isOpen else { return }
    await withCheckedContinuation { continuation in waiters.append(continuation) }
  }

  func open() {
    isOpen = true
    for waiter in waiters { waiter.resume() }
    waiters.removeAll()
  }
}

/// Pauses an operation: `reached` opens when it starts, it continues after `release`.
struct Checkpoint: Sendable {
  let reached = Gate()
  let release = Gate()

  func pass() async {
    await reached.open()
    await release.wait()
  }
}

/// A repository with scripted failures and pauses, to reproduce races and interruptions.
actor ScriptedRepository: NoteRepository {
  struct Failure: Error {}

  private let base: InMemoryNoteRepository
  private var failingInserts: Int
  private let insertCheckpoint: Checkpoint?
  private let deleteCheckpoint: Checkpoint?

  init(
    _ notes: [NoteSummary] = [], failingInserts: Int = 0,
    insertCheckpoint: Checkpoint? = nil, deleteCheckpoint: Checkpoint? = nil
  ) {
    base = InMemoryNoteRepository(notes)
    self.failingInserts = failingInserts
    self.insertCheckpoint = insertCheckpoint
    self.deleteCheckpoint = deleteCheckpoint
  }

  func allNotes() async throws -> [NoteSummary] { await base.allNotes() }
  func note(id: UUID) async throws -> NoteSummary? { await base.note(id: id) }
  func note(deliveryID: UUID) async throws -> NoteSummary? {
    await base.note(deliveryID: deliveryID)
  }
  func allIDs() async throws -> Set<UUID> { await base.allIDs() }

  func insert(_ note: NoteSummary, deliveryID: UUID?) async throws {
    await insertCheckpoint?.pass()
    if failingInserts > 0 {
      failingInserts -= 1
      throw Failure()
    }
    await base.insert(note, deliveryID: deliveryID)
  }

  func update(id: UUID, _ change: NoteChange) async throws { try await base.update(id: id, change) }

  func delete(id: UUID) async throws {
    await deleteCheckpoint?.pass()
    await base.delete(id: id)
  }
}

/// Review findings 1–3: shared deliveries, duplicate processing, reconciliation races.
@Suite("Delivery and storage regressions")
struct DeliveryRegressionTests {
  let temp = TemporaryDirectory()
  var files: NoteFileStore { NoteFileStore(root: temp.url.appending(path: "Notes")) }
  var inbox: InboxService { InboxService(root: temp.url.appending(path: "Inbox")) }

  private func delivery(
    _ id: UUID, html: String = Samples.quiz, name: String = "ders.html"
  )
    -> ImportRequest
  {
    ImportRequest(
      payload: .file(Data(html.utf8), filename: name), source: .shareExtension, deliveryID: id)
  }

  // MARK: - Finding 2: one delivery, one note

  @Test("The same delivery imported twice at once yields one record and one folder")
  func concurrentSameDelivery() async throws {
    let repository = InMemoryNoteRepository()
    let service = ImportService(repository: repository, files: files)
    let id = UUID()

    async let first = service.importNote(delivery(id))
    async let second = service.importNote(delivery(id))
    let notes = try await [first, second]

    #expect(notes[0].id == notes[1].id)
    #expect(await repository.allIDs() == [notes[0].id])
    #expect(try files.storedIDs() == [notes[0].id])
  }

  @Test("A share waiting while the library could not open is imported exactly once after")
  func deliveryWaitsForTheLibrary() async throws {
    let inbox = self.inbox
    let id = try inbox.deliver(Data(Samples.quiz.utf8), kind: .file, filename: "ders.html")
    // The library is unavailable: nothing processes the inbox, the delivery waits.
    #expect(try inbox.readyDeliveries().map(\.id) == [id])

    // It opens; two windows become active and process the inbox at the same time.
    let repository = InMemoryNoteRepository()
    let processor = InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files))
    async let first = processor.process(fallbackEncodings: [])
    async let second = processor.process(fallbackEncodings: [])
    let results = await [first, second]

    // The slower pass may find the delivery already gone; it is never rejected.
    #expect(results.allSatisfy { $0.rejected.isEmpty })
    #expect(await repository.allIDs().count == 1, "one note")
    #expect(try files.storedIDs().count == 1, "one folder")
    #expect(try inbox.readyDeliveries().isEmpty, "removed from the inbox")
    let again = await processor.process(fallbackEncodings: [])
    #expect(again.imported.isEmpty, "nothing left to import")
  }

  @Test("A delivery whose record could not be saved is retried without duplicates")
  func retryAfterFailedInsert() async throws {
    let repository = ScriptedRepository(failingInserts: 1)
    let service = ImportService(repository: repository, files: files)
    let id = UUID()

    await #expect(throws: ImportError.storage) { try await service.importNote(delivery(id)) }
    let note = try await service.importNote(delivery(id))

    #expect(try await repository.allIDs() == [note.id])
    #expect(try files.storedIDs() == [note.id])
  }

  @Test("A failed SwiftData save rolls the insert back, so the same delivery can be retried")
  func swiftDataSaveFailureRollsBack() async throws {
    let repository = SwiftDataNoteRepository(modelContainer: try TestStores.notes())
    await repository.simulateSaveFailures(1)
    let service = ImportService(repository: repository, files: files)
    let id = UUID()

    await #expect(throws: ImportError.storage) { try await service.importNote(delivery(id)) }
    // Without a rollback the unsaved insert stays visible and blocks the retry.
    #expect(try await repository.allIDs().isEmpty)

    let note = try await service.importNote(delivery(id))
    #expect(note.id == id)
    #expect(try await repository.allIDs() == [id])
    #expect(try files.storedIDs() == [id])
  }

  @Test(
    "A file opened in the app whose record could not be saved: the retry makes one note",
    arguments: [false, true])
  func openedFileRetryMakesOneNote(swiftData: Bool) async throws {
    let repository: any NoteRepository
    if swiftData {
      let store = SwiftDataNoteRepository(modelContainer: try TestStores.notes())
      await store.simulateSaveFailures(1)
      repository = store
    } else {
      repository = ScriptedRepository(failingInserts: 1)
    }
    let service = ImportService(repository: repository, files: files)
    // No delivery id: the opened-files queue retries the same bytes as a new request.
    let opened = ImportRequest(
      payload: .file(Data(Samples.quiz.utf8), filename: "ders.html"), source: .openIn)

    await #expect(throws: ImportError.storage) { try await service.importNote(opened) }
    #expect(try await repository.allIDs().isEmpty, "nothing half-saved")
    #expect(try files.storedIDs().isEmpty, "no files left behind")

    let note = try await service.importNote(opened)
    #expect(try await repository.allIDs() == [note.id], "exactly one note")
    #expect(try files.storedIDs() == [note.id])
  }

  @Test("A retry after an interrupted write reuses the files already written")
  func retryAfterInterruptedWrite() async throws {
    let repository = InMemoryNoteRepository()
    let id = UUID()
    let earlier = NoteSummary(id: id, title: "Earlier", source: .shareExtension, byteSize: 1)
    try files.create(
      id: id, original: Data(Samples.quiz.utf8), render: "r",
      meta: NoteMeta(earlier, deliveryID: id))

    let note = try await ImportService(repository: repository, files: files)
      .importNote(delivery(id))

    #expect(note.id == id)
    #expect(note.title == "Earlier")
    #expect(await repository.allIDs() == [id])
    #expect(try files.storedIDs() == [id])
  }

  @Test("Two deliveries of files with the same name stay two notes")
  func sameNameDifferentDeliveries() async throws {
    let repository = InMemoryNoteRepository()
    let service = ImportService(repository: repository, files: files)
    let first = try await service.importNote(delivery(UUID()))
    let second = try await service.importNote(delivery(UUID()))

    #expect(first.id != second.id)
    #expect(await repository.allIDs().count == 2)
    #expect(try files.storedIDs().count == 2)
  }

  // MARK: - Finding 1: rejected shares surface, temporary failures retry

  @Test("Inbox: a page imports, a plain message is rejected, both leave the inbox")
  func inboxImportsAndRejects() async throws {
    let repository = InMemoryNoteRepository()
    let processor = InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files))
    try inbox.deliver(Data(Samples.quiz.utf8), kind: .file, filename: "a.html")
    try inbox.deliver(Data("See you at 5!".utf8), kind: .text, filename: nil)
    try inbox.deliver(
      Data("Here:\n```html\n\(Samples.quiz)\n```".utf8), kind: .text, filename: nil)

    let result = await processor.process(fallbackEncodings: [.windowsCP1252])

    #expect(result.imported.count == 2)
    #expect(result.rejected == [.notHTMLDocument(kind: .plainText)])
    #expect(result.retryLater == 0)
    #expect(try inbox.readyDeliveries().isEmpty)
  }

  @Test("Inbox: a storage failure keeps the delivery and the next pass imports it once")
  func inboxRetriesAfterStorageFailure() async throws {
    let repository = ScriptedRepository(failingInserts: 1)
    let processor = InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files))
    let id = try inbox.deliver(Data(Samples.quiz.utf8), kind: .file, filename: "a.html")

    let first = await processor.process(fallbackEncodings: [.windowsCP1252])
    #expect(first.retryLater == 1)
    #expect(try inbox.readyDeliveries().map(\.id) == [id])

    let second = await processor.process(fallbackEncodings: [.windowsCP1252])
    #expect(second.imported.map(\.id) == [id])
    #expect(try inbox.readyDeliveries().isEmpty)
    #expect(try await repository.allIDs() == [id])
  }

  // MARK: - Finding 3: reconciliation never interrupts work in progress

  @Test("Reconciliation started mid-import waits instead of 'recovering' the import")
  func reconcileWaitsForImport() async throws {
    let lock = StorageLock()
    let checkpoint = Checkpoint()
    let repository = ScriptedRepository(insertCheckpoint: checkpoint)
    let service = ImportService(repository: repository, files: files, lock: lock)
    let reconciler = Reconciler(repository: repository, files: files, lock: lock)

    let importing = Task { try await service.importNote(delivery(UUID())) }
    await checkpoint.reached.wait()  // files written, record not yet inserted, lock held
    let reconciling = Task { try await reconciler.run() }
    #expect(await waitUntilQueued(on: lock), "reconciliation must wait for the lock")
    await checkpoint.release.open()
    let note = try await importing.value
    let report = try await reconciling.value

    #expect(report == ReconcileReport())
    #expect(try await repository.allIDs() == [note.id])
    #expect(try files.storedIDs() == [note.id])
  }

  @Test("Reconciliation started mid-delete waits instead of finishing the delete itself")
  func reconcileWaitsForDelete() async throws {
    let lock = StorageLock()
    let checkpoint = Checkpoint()
    let existing = NoteSummary(title: "Old", source: .paste, byteSize: 1)
    let repository = ScriptedRepository([existing], deleteCheckpoint: checkpoint)
    try files.create(
      id: existing.id, original: Data("o".utf8), render: "r",
      meta: NoteMeta(existing, deliveryID: nil))
    let deleter = NoteDeleter(repository: repository, files: files, lock: lock)
    let reconciler = Reconciler(repository: repository, files: files, lock: lock)

    let deleting = Task { try await deleter.delete(id: existing.id) }
    await checkpoint.reached.wait()  // files gone, record not yet deleted, lock held
    let reconciling = Task { try await reconciler.run() }
    #expect(await waitUntilQueued(on: lock), "reconciliation must wait for the lock")
    await checkpoint.release.open()
    try await deleting.value
    let report = try await reconciling.value

    #expect(report == ReconcileReport())
    #expect(try await repository.allIDs().isEmpty)
    #expect(try files.storedIDs().isEmpty)
  }

  @Test("Leftovers from an earlier interruption are cleaned up and the delivery stays unique")
  func interruptedLeftoversRecover() async throws {
    let repository = InMemoryNoteRepository()
    let deliveryID = UUID()
    let pending = NoteSummary(
      id: deliveryID, title: "Pending", source: .shareExtension, byteSize: 1)
    try files.create(
      id: deliveryID, original: Data(Samples.quiz.utf8), render: "r",
      meta: NoteMeta(pending, deliveryID: deliveryID))
    let orphanRecord = NoteSummary(title: "Gone", source: .paste, byteSize: 1)
    await repository.insert(orphanRecord, deliveryID: nil)
    for leftover in [".staging/\(UUID().uuidString)", ".trash/\(UUID().uuidString)"] {
      try FileManager.default.createDirectory(
        at: files.root.appending(path: leftover), withIntermediateDirectories: true)
    }

    let report = try await Reconciler(repository: repository, files: files).run()
    let retried = try await ImportService(repository: repository, files: files)
      .importNote(delivery(deliveryID))

    #expect(report == ReconcileReport(recovered: 1, removedFiles: 0, removedRecords: 1))
    #expect(retried.id == deliveryID)
    #expect(await repository.allIDs() == [deliveryID])
    let names = try FileManager.default.contentsOfDirectory(atPath: files.root.path())
    #expect(names == [deliveryID.uuidString])
  }

  /// Yields until someone waits on `lock` (bounded, so a missing lock fails the test).
  private func waitUntilQueued(on lock: StorageLock) async -> Bool {
    for _ in 0..<10_000 {
      if await lock.waitingCount > 0 { return true }
      await Task.yield()
    }
    return false
  }

  @Test("The storage lock runs bodies one at a time, in order")
  func lockIsExclusive() async {
    let lock = StorageLock()
    let log = EventLog()
    await withTaskGroup(of: Void.self) { group in
      for index in 0..<5 {
        group.addTask {
          await lock.run {
            await log.enter()
            for _ in 0..<20 { await Task.yield() }
            await log.leave(index)
          }
        }
      }
    }
    #expect(await log.maxConcurrent == 1)
    #expect(await log.finished.count == 5)
  }
}

/// Records how many lock bodies overlap.
actor EventLog {
  private var active = 0
  private(set) var maxConcurrent = 0
  private(set) var finished: [Int] = []

  func enter() {
    active += 1
    maxConcurrent = max(maxConcurrent, active)
  }

  func leave(_ index: Int) {
    active -= 1
    finished.append(index)
  }
}
