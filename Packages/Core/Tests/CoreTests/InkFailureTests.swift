import Foundation
import Testing

@testable import Core

/// What happens to handwriting when the disk is full or a file is gone: it is either saved,
/// still on screen, or reported. It is never dropped in silence.
@MainActor
@Suite("Ink on a failing disk")
struct InkFailureTests {
  private let pdf = Data("%PDF-1.7 working copy".utf8)
  private let a4 = InkSize(width: 595.2, height: 841.8)
  private let directory = FileManager.default.temporaryDirectory
    .appending(path: "InkFailure-\(UUID().uuidString)", directoryHint: .isDirectory)
  private let noteID = UUID()
  private let switches = FailureSwitches()

  private var store: InkStore { InkStore(directory: directory, fileSystem: switches.fileSystem) }

  private func window() async -> InkSession {
    let session = InkSession(noteID: noteID, store: store)
    await session.load()
    return session
  }

  private func data(_ text: String) -> Data { Data(text.utf8) }

  private var files: [String] {
    let path = directory.path(percentEncoded: false)
    return (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
  }

  @Test("First stroke on a full disk: no half-made copy is left, and trying again works")
  func fullDiskAtTheFirstWriting() async throws {
    let window = await window()
    switches.failManifestWrites = true
    await #expect(throws: InkStoreError.writeFailed) {
      try await window.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    }
    #expect(window.workingCopy == nil)
    #expect(files.isEmpty, "\(files)")

    switches.failManifestWrites = false
    try await window.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    window.update(page: 0, drawing: data("first"), from: UUID())
    await window.flush()
    #expect(window.saveState == .saved)
  }

  @Test("A copy without pages or content is refused")
  func emptyCopy() async throws {
    let store = store
    for (document, pages) in [(pdf, 0), (Data(), 1)] {
      await #expect(throws: InkStoreError.writeFailed) {
        try await store.openOrCreateWorkingCopy(
          noteID: noteID, document: document, pageCount: pages, pageSize: a4)
      }
    }
    #expect(files.isEmpty)
  }

  @Test("The copy of another note is not opened for this one")
  func anotherNotesCopy() async throws {
    try await window().createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    let store = store
    await #expect(throws: InkStoreError.wrongPage) {
      try await store.openOrCreateWorkingCopy(
        noteID: UUID(), document: pdf, pageCount: 1, pageSize: a4)
    }
  }

  @Test("A stroke on a full disk stays on screen, is reported, and is saved later")
  func fullDiskWhileWriting() async throws {
    let window = await window()
    try await window.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    switches.failDrawingWrites = true
    window.update(page: 0, drawing: data("one"), from: UUID())
    await window.flush()
    #expect(window.saveState == .failed)
    #expect(window.hasUnsavedChanges)
    #expect(window.drawing(page: 0) == data("one"))

    // Written on while the disk is full: the latest one counts.
    window.update(page: 0, drawing: data("one two"), from: UUID())
    switches.failDrawingWrites = false
    await window.flush()
    #expect(window.saveState == .saved)
    let reopened = await self.window()
    #expect(reopened.drawing(page: 0) == data("one two"))
  }

  @Test("A drawing whose file is gone is reported, and the other pages stay")
  func lostFile() async throws {
    let window = await window()
    try await window.createWorkingCopy(document: pdf, pageCount: 2, pageSize: a4)
    window.update(page: 0, drawing: data("kept"), from: UUID())
    window.update(page: 1, drawing: data("lost"), from: UUID())
    await window.flush()
    let copy = try #require(window.workingCopy)
    for name in files where name.hasSuffix(".drawing") {
      let url = directory.appending(path: name)
      if try Data(contentsOf: url) == data("lost") { try FileManager.default.removeItem(at: url) }
    }
    let store = store
    await #expect(throws: InkStoreError.unreadable) { try await store.drawing(for: copy.pageID(1)) }
    #expect(try await store.drawing(for: copy.pageID(0))?.drawing == data("kept"))
  }

  @Test("Keep Mine on a full disk: both versions stay, and the choice works later")
  func keepMineOnAFullDisk() async throws {
    let first = await window()
    try await first.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    let second = await window()
    first.update(page: 0, drawing: data("A"), from: UUID())
    await first.flush()
    second.update(page: 0, drawing: data("B"), from: UUID())
    await second.flush()
    try #require(second.saveState == .conflict)

    switches.failRecoveredWrites = true
    await second.keepMine(page: 0)
    #expect(second.saveState == .failed)
    #expect(second.conflictedPages == [0], "the question stays")
    #expect(second.drawing(page: 0) == data("B"))
    let page = try #require(second.workingCopy).pageID(0)
    #expect(try await store.drawing(for: page)?.drawing == data("A"))

    switches.failRecoveredWrites = false
    await second.keepMine(page: 0)
    await second.flush()
    #expect(second.saveState == .saved)
    #expect(try await store.drawing(for: page)?.drawing == data("B"))
    #expect(try await store.recoveredDrawings(for: page).contains(data("A")))
  }

  @Test("After the note is deleted nothing is written into its folder again")
  func closedSession() async throws {
    let window = await window()
    try await window.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    window.update(page: 0, drawing: data("ink"), from: UUID())
    window.close()
    try? FileManager.default.removeItem(at: directory)
    window.update(page: 0, drawing: data("more"), from: UUID())
    await window.flush()
    #expect(!files.contains { $0.hasSuffix(".drawing") })
  }
}
