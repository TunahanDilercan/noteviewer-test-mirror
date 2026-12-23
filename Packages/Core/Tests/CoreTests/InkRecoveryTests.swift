import Foundation
import Testing

@testable import Core

/// Phase 1P: the last stroke survives a conflict, and recovered copies come back after
/// the app is reopened. Races are driven by `afterKeepingRecovered`: the test acts at
/// the exact moment a copy has been written, with no fixed waits.
@MainActor
@Suite("Ink recovery")
struct InkRecoveryTests {
  private let pdf = Data("%PDF-1.7 working copy".utf8)
  private let a4 = InkSize(width: 595.2, height: 841.8)
  private let directory = FileManager.default.temporaryDirectory
    .appending(path: "InkRecovery-\(UUID().uuidString)", directoryHint: .isDirectory)
  private let noteID = UUID()
  /// Conflicts happen on page 2 of 2, so "the right page" is checked too.
  private let page = 1

  private func session(_ fileSystem: InkFileSystem = .live) -> InkSession {
    InkSession(noteID: noteID, store: InkStore(directory: directory, fileSystem: fileSystem))
  }

  private func data(_ text: String) -> Data { Data(text.utf8) }

  private func store() async throws -> (InkStore, InkWorkingCopy) {
    let store = InkStore(directory: directory)
    return (store, try #require(try await store.workingCopy()))
  }

  private func storedDrawing() async throws -> Data? {
    let (store, copy) = try await store()
    return try await store.drawing(for: copy.pageID(page))?.drawing
  }

  private func recovered(page index: Int? = nil) async throws -> [Data] {
    let (store, copy) = try await store()
    return try await store.recoveredDrawings(for: copy.pageID(index ?? page))
  }

  /// Window A saved "A" on page 2; window B's "B" conflicts with it. B uses `fileSystem`.
  private func conflict(_ fileSystem: InkFileSystem = .live) async throws -> InkSession {
    let writer = session()
    await writer.load()
    try await writer.createWorkingCopy(document: pdf, pageCount: 2, pageSize: a4)
    writer.update(page: page, drawing: data("base"), from: UUID())
    await writer.flush()

    let windowA = session()
    let windowB = session(fileSystem)
    await windowA.load()
    await windowB.load()
    windowA.update(page: page, drawing: data("A"), from: UUID())
    await windowA.flush()
    windowB.update(page: page, drawing: data("B"), from: UUID())
    await windowB.flush()
    #expect(windowB.saveState == .conflict)
    #expect(windowB.conflictedPages == [page])
    return windowB
  }

  // MARK: - Use Other

  @Test("Use Other: a stroke drawn while my copy is written is kept before the switch")
  func useOtherKeepsStrokeDrawnDuringWrite() async throws {
    let window = try await conflict()
    window.update(page: page, drawing: data("B + circle"), from: UUID())
    var drewDuringWrite = false
    window.afterKeepingRecovered = {
      guard !drewDuringWrite else { return }
      drewDuringWrite = true
      window.update(page: page, drawing: data("B + circle + last letter"), from: UUID())
    }

    await window.useOther(page: page)

    #expect(drewDuringWrite)
    #expect(window.drawing(page: page) == data("A"), "the other version is shown")
    #expect(window.saveState == .saved)
    #expect(try await recovered().contains(data("B + circle + last letter")), "last stroke kept")
    #expect(window.recoveredPages == [page])
  }

  @Test("A second tap (on either choice) while the first choice is writing is ignored")
  func oneDecisionAtATime() async throws {
    let window = try await conflict()
    window.update(page: page, drawing: data("B2"), from: UUID())
    var tappedDuringWrite = false
    window.afterKeepingRecovered = {
      guard !tappedDuringWrite else { return }
      tappedDuringWrite = true
      await window.useOther(page: page)  // the same button again
      await window.keepMine(page: page)  // the other button
      #expect(window.conflictedPages == [page], "still the first choice's to finish")
    }

    await window.useOther(page: page)
    await window.flush()

    #expect(tappedDuringWrite)
    #expect(window.drawing(page: page) == data("A"))
    #expect(try await storedDrawing() == data("A"), "Keep Mine did not save over it")
    #expect(try await recovered().filter { $0 == data("B2") }.count == 1, "written once")
  }

  @Test("Two windows in conflict choose differently at the same time: nothing is lost")
  func twoWindowsChooseDifferently() async throws {
    let writer = session()
    await writer.load()
    try await writer.createWorkingCopy(document: pdf, pageCount: 2, pageSize: a4)
    writer.update(page: page, drawing: data("base"), from: UUID())
    await writer.flush()
    let windowA = session()
    let windowB = session()
    let windowC = session()
    for window in [windowA, windowB, windowC] { await window.load() }
    windowA.update(page: page, drawing: data("A"), from: UUID())
    await windowA.flush()
    for (window, text) in [(windowB, "B"), (windowC, "C")] {
      window.update(page: page, drawing: data(text), from: UUID())
      await window.flush()
      #expect(window.saveState == .conflict)
    }
    windowB.update(page: page, drawing: data("B + last stroke"), from: UUID())
    var choseDuringWrite = false
    windowB.afterKeepingRecovered = {
      guard !choseDuringWrite else { return }
      choseDuringWrite = true
      await windowC.keepMine(page: page)  // while B's copy is being written
      await windowC.flush()
    }

    await windowB.useOther(page: page)
    await windowB.flush()

    #expect(choseDuringWrite)
    #expect(windowC.saveState == .saved)
    #expect(try await storedDrawing() == data("C"), "Keep Mine saved C")
    let kept = try await recovered()
    #expect(kept.contains(data("A")), "A's version kept by C's choice")
    #expect(kept.contains(data("B + last stroke")), "B's last stroke kept by B's choice")

    // B now shows A over an older revision: its next stroke is a conflict, not a loss.
    windowB.update(page: page, drawing: data("A + B's next stroke"), from: UUID())
    await windowB.flush()
    #expect(windowB.saveState == .conflict)
    #expect(try await storedDrawing() == data("C"))
  }

  @Test("Use Other on a full disk: nothing changes, both drawings stay; it works later")
  func useOtherWriteFailureKeepsBoth() async throws {
    let switches = FailureSwitches()
    let window = try await conflict(switches.fileSystem)
    window.update(page: page, drawing: data("B + last stroke"), from: UUID())
    switches.failRecoveredWrites = true

    await window.useOther(page: page)

    #expect(window.saveState == .failed)
    #expect(window.conflictedPages == [page], "the choice is still open")
    #expect(window.drawing(page: page) == data("B + last stroke"), "mine stays on screen")
    #expect(window.hasUnsavedChanges)
    #expect(try await storedDrawing() == data("A"), "the other stays on disk")

    switches.failRecoveredWrites = false
    await window.useOther(page: page)
    #expect(window.drawing(page: page) == data("A"))
    #expect(try await recovered().contains(data("B + last stroke")))
  }

  // MARK: - Restore after reopening

  @Test("Acceptance: conflict, one more stroke, Use Other, reopen, restore, keep editing")
  func lastStrokeComesBackAfterReopening() async throws {
    let window = try await conflict()
    window.update(page: page, drawing: data("B + last stroke"), from: UUID())
    await window.useOther(page: page)
    #expect(window.drawing(page: page) == data("A"))

    // The app is closed and opened again: a new session over the same disk.
    let reopened = session()
    await reopened.load()
    #expect(reopened.recoveredPages == [page], "Recover Drawing shows on page 2 only")
    #expect(reopened.drawing(page: page) == data("A"))

    let result = await reopened.restoreRecovered(page: page)

    #expect(result == .restored)
    #expect(reopened.drawing(page: page) == data("B + last stroke"))
    #expect(try await storedDrawing() == data("B + last stroke"), "saved on the same copy")
    #expect(try await recovered().contains(data("A")), "what was on the page is kept")
    #expect(reopened.recoveredPages == [page], "and can be restored the same way")
    #expect(try await recovered(page: 0).isEmpty, "page 1 untouched")

    // Editable again from the restored drawing.
    reopened.update(page: page, drawing: data("B + last stroke + fix"), from: UUID())
    await reopened.flush()
    #expect(reopened.saveState == .saved)
    #expect(try await storedDrawing() == data("B + last stroke + fix"))
  }

  @Test("Restore keeps a stroke drawn while the current drawing is set aside")
  func restoreKeepsStrokeDrawnDuringWrite() async throws {
    let window = try await conflict()
    await window.useOther(page: page)
    window.update(page: page, drawing: data("A + note"), from: UUID())
    await window.flush()
    var drewDuringWrite = false
    window.afterKeepingRecovered = {
      guard !drewDuringWrite else { return }
      drewDuringWrite = true
      window.update(page: page, drawing: data("A + note + dot"), from: UUID())
    }

    #expect(await window.restoreRecovered(page: page) == .restored)

    #expect(window.drawing(page: page) == data("B"))
    #expect(try await recovered().contains(data("A + note + dot")))
  }

  @Test("Storage failure during restore: both the copy and the current drawing are kept")
  func restoreWriteFailureKeepsBoth() async throws {
    let switches = FailureSwitches()
    _ = try await conflict()
    let reopened = session(switches.fileSystem)
    await reopened.load()
    await reopened.useOther(page: page)  // nothing to decide in a new session: no-op
    #expect(reopened.drawing(page: page) == data("A"))
    switches.failRecoveredWrites = true

    #expect(await reopened.restoreRecovered(page: page) == .failed)

    #expect(reopened.drawing(page: page) == data("A"), "current drawing unchanged")
    #expect(try await storedDrawing() == data("A"))
    #expect(try await recovered().contains(data("B")), "the recovered copy is still there")
    #expect(reopened.recoveredPages == [page])
  }

  @Test("Restore whose save fails: no success, both drawings kept, Try Again saves it")
  func restoreSaveFailureIsNotSuccess() async throws {
    let switches = FailureSwitches()
    _ = try await conflict()  // on disk: revision "A", recovered copy "B"
    let reopened = session(switches.fileSystem)
    await reopened.load()
    reopened.update(page: page, drawing: data("A + unsaved"), from: UUID())
    switches.failRevisionWrites = true  // copies can be written, the page cannot

    #expect(await reopened.restoreRecovered(page: page) == .notSaved, "never .restored")

    #expect(reopened.saveState == .failed, "the not-saved bar with Try Again is shown")
    #expect(reopened.hasUnsavedChanges)
    #expect(reopened.drawing(page: page) == data("B"), "on screen and editable")
    #expect(try await storedDrawing() == data("A"), "last good revision unchanged")
    let kept = try await recovered()
    #expect(kept.contains(data("B")), "the recovered copy is not removed")
    #expect(kept.contains(data("A + unsaved")), "the replaced drawing is kept")
    #expect(reopened.recoveredPages == [page])

    switches.failRevisionWrites = false
    reopened.retry()
    await reopened.flush()
    #expect(reopened.saveState == .saved)
    #expect(try await storedDrawing() == data("B"))
  }

  @Test("An unreadable recovered copy is reported and changes nothing")
  func unreadableCopy() async throws {
    let switches = FailureSwitches()
    _ = try await conflict()
    let reopened = session(switches.fileSystem)
    await reopened.load()
    switches.failRecoveredReads = true

    #expect(await reopened.restoreRecovered(page: page) == .unreadable)
    #expect(reopened.drawing(page: page) == data("A"))
    #expect(reopened.recoveredPages == [page])
  }

  @Test("A page without recovered copies has nothing to restore")
  func nothingToRestore() async throws {
    _ = try await conflict()
    let reopened = session()
    await reopened.load()
    #expect(await reopened.restoreRecovered(page: 0) == .nothingToRestore)
  }

  // MARK: - Store

  @Test("Recovered copies: per page, in the order kept (same millisecond too), old names first")
  func copiesInOrder() async throws {
    _ = try await conflict()
    let (store, copy) = try await store()
    let id = copy.pageID(page)
    let sameMoment = Date(timeIntervalSince1970: 4_000_000_000)
    for name in ["first", "second", "third"] {
      try await store.keepRecovered(data(name), for: id, at: sameMoment)
    }
    // A name from before timestamps were added.
    let legacy = "\(copy.id.uuidString)-p\(page)-\(UUID().uuidString).drawing"
    try InkFileSystem.live.write(
      data("legacy"), directory.appending(path: "recovered").appending(path: legacy))

    let drawings = try await store.recoveredDrawings(for: id)
    #expect(drawings.first == data("legacy"))
    #expect(Array(drawings.suffix(3)) == ["first", "second", "third"].map(data))
    #expect(await store.pagesWithRecoveredCopies(of: copy) == [page])
  }
}
