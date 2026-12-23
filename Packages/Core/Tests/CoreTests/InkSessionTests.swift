import Foundation
import Testing

@testable import Core

@MainActor
@Suite("InkSession")
struct InkSessionTests {
  private let pdf = Data("%PDF-1.7 working copy".utf8)
  private let a4 = InkSize(width: 595.2, height: 841.8)
  private let directory = FileManager.default.temporaryDirectory
    .appending(path: "InkSession-\(UUID().uuidString)", directoryHint: .isDirectory)
  private let noteID = UUID()

  private func session(_ fileSystem: InkFileSystem = .live) -> InkSession {
    InkSession(noteID: noteID, store: InkStore(directory: directory, fileSystem: fileSystem))
  }

  private func storedDrawing(page: Int = 0) async throws -> Data? {
    let store = InkStore(directory: directory)
    let copy = try #require(try await store.workingCopy())
    return try await store.drawing(for: copy.pageID(page))?.drawing
  }

  private func recovered(page: Int = 0) async throws -> [Data] {
    let store = InkStore(directory: directory)
    let copy = try #require(try await store.workingCopy())
    return try await store.recoveredDrawings(for: copy.pageID(page))
  }

  /// Opens a working copy and saves `drawing` on page 0.
  private func noteWithDrawing(_ drawing: String) async throws -> InkSession {
    let writer = session()
    await writer.load()
    try await writer.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    writer.update(page: 0, drawing: Data(drawing.utf8), from: UUID())
    await writer.flush()
    #expect(writer.saveState == .saved)
    return writer
  }

  @Test("Reopening brings back the same drawing, and editing continues from it")
  func reopenRestoresDrawing() async throws {
    let first = try await noteWithDrawing("circle")
    let reopened = session()
    await reopened.load()
    #expect(reopened.loadState == .loaded)
    #expect(reopened.changeCount > 0, "views showing the drawing are told it arrived")
    #expect(reopened.workingCopy == first.workingCopy)
    #expect(reopened.drawing(page: 0) == Data("circle".utf8))

    let before = reopened.changeCount
    reopened.update(page: 0, drawing: Data("circle minus last letter".utf8), from: UUID())
    #expect(reopened.changeCount > before)
    await reopened.flush()
    #expect(reopened.saveState == .saved)
    #expect(try await storedDrawing() == Data("circle minus last letter".utf8))
  }

  @Test("Unreadable ink: loading fails visibly, nothing is created, Try Again reads again")
  func loadFailureRetries() async throws {
    _ = try await noteWithDrawing("circle")
    let switches = FailureSwitches()
    switches.failManifestReads = true
    let reopened = session(switches.fileSystem)

    await reopened.load()
    #expect(reopened.loadState == .failed)
    #expect(reopened.workingCopy == nil)
    await #expect(throws: InkStoreError.unreadable) {
      try await reopened.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    }

    switches.failManifestReads = false
    await reopened.load()  // Try Again
    #expect(reopened.loadState == .loaded)
    #expect(reopened.drawing(page: 0) == Data("circle".utf8))
  }

  @Test("A failed save is shown, keeps the last good drawing on disk, and retries")
  func failedSaveRetries() async throws {
    let switches = FailureSwitches()
    _ = try await noteWithDrawing("good")
    let writer = session(switches.fileSystem)
    await writer.load()

    switches.failDrawingWrites = true
    writer.update(page: 0, drawing: Data("good + last word".utf8), from: UUID())
    await writer.flush()
    #expect(writer.saveState == .failed)
    #expect(writer.hasUnsavedChanges)
    #expect(try await storedDrawing() == Data("good".utf8))

    switches.failDrawingWrites = false
    writer.retry()
    await writer.flush()
    #expect(writer.saveState == .saved)
    #expect(try await storedDrawing() == Data("good + last word".utf8))
  }

  @Test("Conflict: a stroke made while the newer version is read is kept; never 'saved'")
  func conflictKeepsStrokeMadeDuringRead() async throws {
    _ = try await noteWithDrawing("base")
    let windowA = session()
    let windowB = session()
    await windowA.load()
    await windowB.load()

    // A saves revision 2; B still thinks revision 1 is the latest.
    windowA.update(page: 0, drawing: Data("A: base + arrow".utf8), from: UUID())
    await windowA.flush()

    // B draws; its save is stale. While B reads A's version, the user draws again.
    windowB.afterReadingNewerRevision = {
      windowB.update(page: 0, drawing: Data("B: base + word + letter".utf8), from: UUID())
    }
    windowB.update(page: 0, drawing: Data("B: base + word".utf8), from: UUID())
    await windowB.flush()

    #expect(windowB.saveState == .conflict, "not reported as saved")
    #expect(windowB.conflictedPages == [0])
    #expect(windowB.hasUnsavedChanges)
    #expect(windowB.drawing(page: 0) == Data("B: base + word + letter".utf8), "on screen")
    #expect(try await storedDrawing() == Data("A: base + arrow".utf8), "newer kept on disk")
    #expect(try await recovered() == [Data("B: base + word + letter".utf8)], "and B on disk")
  }

  @Test("Conflict → Keep Mine: mine is saved, the other version stays recoverable")
  func keepMineIsLossless() async throws {
    let (windowB, _) = try await conflictedWindow()
    await windowB.keepMine(page: 0)
    await windowB.flush()
    #expect(windowB.saveState == .saved)
    #expect(try await storedDrawing() == Data("B".utf8))
    #expect(try await recovered().contains(Data("A".utf8)))
  }

  @Test("Conflict → Use Other: the other is shown, my latest version stays recoverable")
  func useOtherIsLossless() async throws {
    let (windowB, _) = try await conflictedWindow()
    // Still writing before choosing.
    windowB.update(page: 0, drawing: Data("B + more".utf8), from: UUID())
    await windowB.flush()
    #expect(windowB.saveState == .conflict)

    await windowB.useOther(page: 0)
    #expect(windowB.drawing(page: 0) == Data("A".utf8))
    #expect(windowB.saveState == .saved)
    #expect(try await recovered().contains(Data("B + more".utf8)))
  }

  /// B's save of "B" conflicts with A's saved "A".
  private func conflictedWindow() async throws -> (InkSession, InkSession) {
    _ = try await noteWithDrawing("base")
    let windowA = session()
    let windowB = session()
    await windowA.load()
    await windowB.load()
    windowA.update(page: 0, drawing: Data("A".utf8), from: UUID())
    await windowA.flush()
    windowB.update(page: 0, drawing: Data("B".utf8), from: UUID())
    await windowB.flush()
    #expect(windowB.saveState == .conflict)
    return (windowB, windowA)
  }
}
