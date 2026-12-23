import Core
import Foundation
import Testing

@testable import Persistence

/// Deleting is all or nothing: a note whose record cannot be deleted keeps its files,
/// handwriting included.
@Suite("Deleting a note")
struct NoteDeleterTests {
  /// Fails the first `failures` deletes, the way a store that cannot save does.
  private actor FlakyDelete: NoteRepository {
    struct Failure: Error {}

    private let base: InMemoryNoteRepository
    private var failures: Int

    init(_ notes: [NoteSummary], failures: Int) {
      base = InMemoryNoteRepository(notes)
      self.failures = failures
    }

    func allNotes() async throws -> [NoteSummary] { await base.allNotes() }
    func note(id: UUID) async throws -> NoteSummary? { await base.note(id: id) }
    func note(deliveryID: UUID) async throws -> NoteSummary? {
      await base.note(deliveryID: deliveryID)
    }
    func allIDs() async throws -> Set<UUID> { await base.allIDs() }
    func insert(_ note: NoteSummary, deliveryID: UUID?) async throws {
      await base.insert(note, deliveryID: deliveryID)
    }
    func update(id: UUID, _ change: NoteChange) async throws {
      try await base.update(id: id, change)
    }

    func delete(id: UUID) async throws {
      if failures > 0 {
        failures -= 1
        throw Failure()
      }
      await base.delete(id: id)
    }
  }

  private let temp = TemporaryDirectory()
  private var files: NoteFileStore { NoteFileStore(root: temp.url.appending(path: "Notes")) }

  @Test("A delete that fails at the record leaves the note whole; the next one succeeds")
  func failedDeletePutsTheFilesBack() async throws {
    let existing = NoteSummary(title: "Old", source: .paste, byteSize: 1)
    let repository = FlakyDelete([existing], failures: 1)
    try files.create(
      id: existing.id, original: Data("o".utf8), render: "r",
      meta: NoteMeta(existing, deliveryID: nil))
    let ink = files.inkDirectory(for: existing.id)
    try FileManager.default.createDirectory(at: ink, withIntermediateDirectories: true)
    try Data("stroke".utf8).write(to: ink.appending(path: "0.drawing"))
    let deleter = NoteDeleter(repository: repository, files: files)

    await #expect(throws: FlakyDelete.Failure.self) {
      try await deleter.delete(id: existing.id)
    }
    #expect(try await repository.allIDs() == [existing.id])
    #expect(try files.original(id: existing.id) == Data("o".utf8))
    #expect(try Data(contentsOf: ink.appending(path: "0.drawing")) == Data("stroke".utf8))

    try await deleter.delete(id: existing.id)
    #expect(try await repository.allIDs().isEmpty)
    #expect(try files.storedIDs().isEmpty)
    let trash = files.root.appending(path: ".trash").path(percentEncoded: false)
    #expect(try FileManager.default.contentsOfDirectory(atPath: trash).isEmpty)
  }

  @Test("A record without files can still be deleted")
  func missingFiles() async throws {
    let orphan = NoteSummary(title: "Gone", source: .paste, byteSize: 1)
    let repository = InMemoryNoteRepository([orphan])
    try await NoteDeleter(repository: repository, files: files).delete(id: orphan.id)
    #expect(await repository.allIDs().isEmpty)
  }
}
