import Foundation
import Testing

@testable import Core

/// Which pages the user wrote on, oldest first: decides whether a note opens showing its
/// writing, on which page, and whether the library marks it.
@MainActor
@Suite("Ink written pages")
struct InkWrittenPagesTests {
  private let pdf = Data("%PDF-1.7 working copy".utf8)
  private let a4 = InkSize(width: 595.2, height: 841.8)
  private let directory = FileManager.default.temporaryDirectory
    .appending(path: "InkWritten-\(UUID().uuidString)", directoryHint: .isDirectory)
  private let noteID = UUID()

  private func store() -> InkStore {
    InkStore(directory: directory, isBlank: { $0 == Data("blank".utf8) })
  }

  private func openSession() async throws -> InkSession {
    let session = InkSession(noteID: noteID, store: store())
    await session.load()
    if session.workingCopy == nil {
      try await session.createWorkingCopy(document: pdf, pageCount: 10, pageSize: a4)
    }
    return session
  }

  private func write(_ text: String, page: Int, in session: InkSession) async {
    session.update(page: page, drawing: Data(text.utf8), from: UUID())
    await session.flush()
    #expect(session.saveState == .saved)
  }

  @Test("A note never written on, or with only an empty working copy, has no writing")
  func emptyWorkingCopyIsNotWritten() async throws {
    #expect(try await store().writtenPages().isEmpty)
    let session = try await openSession()
    #expect(session.writtenPages.isEmpty)
    #expect(session.lastWrittenPage == nil)
    #expect(try await store().writtenPages().isEmpty)
  }

  @Test("Writing only on page 8 opens page 8, also after reopening")
  func onlyPageEight() async throws {
    let session = try await openSession()
    await write("circle", page: 7, in: session)
    #expect(session.lastWrittenPage == 7)
    #expect(try await openSession().lastWrittenPage == 7)
  }

  @Test("The last written page wins, not the highest page or the most edited one")
  func lastWrittenPageWins() async throws {
    let session = try await openSession()
    await write("a", page: 7, in: session)
    await write("ab", page: 7, in: session)
    await write("b", page: 2, in: session)
    #expect(try await openSession().writtenPages == [7, 2])
    await write("abc", page: 7, in: session)
    #expect(try await openSession().writtenPages == [2, 7])
  }

  @Test("Erasing a page's last stroke falls back to the page before; erasing all: not written")
  func erasingRemovesThePage() async throws {
    let session = try await openSession()
    await write("a", page: 2, in: session)
    await write("b", page: 7, in: session)
    await write("blank", page: 7, in: session)
    #expect(session.writtenPages == [2])
    await write("blank", page: 2, in: session)
    #expect(session.writtenPages.isEmpty)
    #expect(try await openSession().lastWrittenPage == nil)
  }

  @Test("Two pages written before one save finishes are both kept")
  func pagesWrittenTogether() async throws {
    let session = try await openSession()
    session.update(page: 4, drawing: Data("a".utf8), from: UUID())
    session.update(page: 1, drawing: Data("b".utf8), from: UUID())
    await session.flush()
    #expect(!session.hasUnsavedChanges)
    #expect(Set(session.writtenPages) == [1, 4])
    #expect(session.lastWrittenPage == 1, "the page written last, not the one saved last")
  }

  @Test("Paused for a delete that fails: nothing is written meanwhile, nothing is lost")
  func pausedSavingKeepsStrokes() async throws {
    let session = try await openSession()
    await session.pauseSaving()
    session.update(page: 3, drawing: Data("meanwhile".utf8), from: UUID())
    await session.flush()
    #expect(session.hasUnsavedChanges)
    #expect(try await store().writtenPages().isEmpty, "the folder was left alone")

    session.resumeSaving()
    await session.flush()
    #expect(session.saveState == .saved)
    #expect(try await openSession().lastWrittenPage == 3)
  }

  @Test("A note deleted in another window gets no new ink folder")
  func deletedNoteCannotBeWrittenOn() async throws {
    let session = InkSession(
      noteID: noteID, store: InkStore(directory: directory, noteExists: { false }))
    await session.load()
    await #expect(throws: InkStoreError.writeFailed) {
      try await session.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)))
  }

  @Test("A damaged recovered drawing is not put on the page, and is kept")
  func damagedRecoveredCopy() async throws {
    let store = InkStore(directory: directory, isReadable: { $0 != Data("damaged".utf8) })
    let session = InkSession(noteID: noteID, store: store)
    await session.load()
    try await session.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    await write("mine", page: 0, in: session)
    let page = try #require(session.workingCopy).pageID(0)
    try await store.keepRecovered(Data("damaged".utf8), for: page)
    await session.refreshRecoveredPages()

    #expect(await session.restoreRecovered(page: 0) == .unreadable)
    #expect(session.drawing(page: 0) == Data("mine".utf8))
    #expect(await store.recoveredCopies(for: page).count == 1)
  }

  @Test("Listeners hear when the note gets its first writing and loses its last")
  func reportsWritingChanges() async throws {
    let session = try await openSession()
    var heard: [Bool] = []
    session.onHasWritingChange = { heard.append($0) }
    await write("a", page: 0, in: session)
    await write("ab", page: 0, in: session)
    await write("blank", page: 0, in: session)
    #expect(heard == [true, false])
  }

  @Test("Choosing the other version also takes over whether the page is written")
  func otherVersionIsBlank() async throws {
    let session = try await openSession()
    await write("a", page: 0, in: session)
    let other = store()
    let copy = try #require(session.workingCopy)
    try await other.save(Data("blank".utf8), for: copy.pageID(0), baseRevision: 1)

    session.update(page: 0, drawing: Data("ab".utf8), from: UUID())
    await session.flush()
    #expect(session.saveState == .conflict)
    await session.useOther(page: 0)
    #expect(session.writtenPages.isEmpty)
  }

  @Test("A manifest from before this information is read from its drawings")
  func oldManifest() async throws {
    let session = try await openSession()
    await write("a", page: 3, in: session)
    await write("blank", page: 5, in: session)
    let url = directory.appending(path: InkStore.manifestName)
    var json = try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let pages = try #require(json["pages"] as? [String: [String: Any]])
    json["pages"] = pages.mapValues { $0.filter { ["revision", "file"].contains($0.key) } }
    try JSONSerialization.data(withJSONObject: json).write(to: url)

    let reopened = try await openSession()
    #expect(reopened.loadState == .loaded)
    #expect(reopened.writtenPages == [3])
    await write("b", page: 1, in: reopened)
    #expect(reopened.writtenPages == [3, 1])
  }

  @Test("A failed save does not count as written until it is on disk")
  func failedSave() async throws {
    let session = try await openSession()
    let file = directory.appending(path: InkStore.manifestName)
    let manifest = try Data(contentsOf: file)
    try Data("damaged".utf8).write(to: file)
    session.update(page: 6, drawing: Data("a".utf8), from: UUID())
    await session.flush()
    #expect(session.saveState == .failed)
    #expect(session.writtenPages.isEmpty)

    try manifest.write(to: file)
    session.retry()
    await session.flush()
    #expect(session.lastWrittenPage == 6)
  }
}
