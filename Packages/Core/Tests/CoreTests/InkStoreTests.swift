import Foundation
import Testing

@testable import Core

@Suite("InkStore")
struct InkStoreTests {
  private let root = FileManager.default.temporaryDirectory
    .appending(path: "InkStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
  private let pdf = Data("%PDF-1.7 working copy".utf8)
  private let a4 = InkSize(width: 595.2, height: 841.8)

  private func noteDirectory(_ noteID: UUID) -> URL {
    root.appending(path: noteID.uuidString).appending(path: "ink")
  }

  private func makeCopy(
    _ store: InkStore, noteID: UUID, pages: Int = 1
  ) async throws -> InkWorkingCopy {
    try await store.openOrCreateWorkingCopy(
      noteID: noteID, document: pdf, pageCount: pages, pageSize: a4)
  }

  @Test("A drawing saved on a page comes back, editable, after reopening the note")
  func reopenReturnsSameDrawing() async throws {
    let noteID = UUID()
    let first = InkStore(directory: noteDirectory(noteID))
    let copy = try await makeCopy(first, noteID: noteID)
    let circle = Data("circle around the diagram".utf8)
    #expect(try await first.save(circle, for: copy.pageID(0), baseRevision: 0) == 1)

    // A new store instance = the note opened again later (or after a relaunch).
    let reopened = InkStore(directory: noteDirectory(noteID))
    let sameCopy = try await makeCopy(reopened, noteID: noteID)
    #expect(sameCopy == copy, "the working copy is reused, never re-laid out")
    let snapshot = try #require(try await reopened.drawing(for: copy.pageID(0)))
    #expect(snapshot == InkPageSnapshot(drawing: circle, revision: 1))

    // Editing (erasing part of it) continues from that revision.
    let erased = Data("half a circle".utf8)
    #expect(try await reopened.save(erased, for: copy.pageID(0), baseRevision: 1) == 2)
    #expect(try await reopened.drawing(for: copy.pageID(0))?.drawing == erased)
  }

  @Test("Two notes with the same title keep their own ink")
  func sameTitleNotesDoNotMix() async throws {
    // Titles are not part of any ink path or id: only note ids are.
    let firstNote = UUID()
    let secondNote = UUID()
    let first = InkStore(directory: noteDirectory(firstNote))
    let second = InkStore(directory: noteDirectory(secondNote))
    let firstCopy = try await makeCopy(first, noteID: firstNote)
    let secondCopy = try await makeCopy(second, noteID: secondNote)

    try await first.save(Data("first".utf8), for: firstCopy.pageID(0), baseRevision: 0)
    try await second.save(Data("second".utf8), for: secondCopy.pageID(0), baseRevision: 0)

    #expect(try await first.drawing(for: firstCopy.pageID(0))?.drawing == Data("first".utf8))
    #expect(try await second.drawing(for: secondCopy.pageID(0))?.drawing == Data("second".utf8))
    // A page id from the other note is refused instead of read or overwritten.
    await #expect(throws: InkStoreError.wrongPage) {
      try await first.save(Data("x".utf8), for: secondCopy.pageID(0), baseRevision: 1)
    }
    await #expect(throws: InkStoreError.wrongPage) {
      _ = try await first.drawing(for: secondCopy.pageID(0))
    }
  }

  @Test("A failed write keeps the last good drawing, and retrying succeeds")
  func failedSaveKeepsLastGood() async throws {
    let noteID = UUID()
    let switches = FailureSwitches()
    let store = InkStore(directory: noteDirectory(noteID), fileSystem: switches.fileSystem)
    let copy = try await makeCopy(store, noteID: noteID)
    let good = Data("good".utf8)
    try await store.save(good, for: copy.pageID(0), baseRevision: 0)
    let lastGood = InkPageSnapshot(drawing: good, revision: 1)

    // Disk full while writing the new revision.
    switches.failDrawingWrites = true
    await #expect(throws: InkStoreError.writeFailed) {
      try await store.save(Data("lost?".utf8), for: copy.pageID(0), baseRevision: 1)
    }
    #expect(try await store.drawing(for: copy.pageID(0)) == lastGood)

    // Revision written, but switching the manifest fails.
    switches.failDrawingWrites = false
    switches.failManifestWrites = true
    await #expect(throws: InkStoreError.writeFailed) {
      try await store.save(Data("lost?".utf8), for: copy.pageID(0), baseRevision: 1)
    }
    #expect(try await store.drawing(for: copy.pageID(0)) == lastGood)

    // Retry with the same base once the disk is fine again.
    switches.failManifestWrites = false
    let newer = Data("newer".utf8)
    #expect(try await store.save(newer, for: copy.pageID(0), baseRevision: 1) == 2)
    #expect(try await store.drawing(for: copy.pageID(0))?.drawing == newer)
    try await store.removeUnreferencedFiles()
    let files = try FileManager.default.contentsOfDirectory(
      atPath: noteDirectory(noteID).path(percentEncoded: false))
    #expect(files.filter { $0.hasSuffix(".drawing") }.count == 1, "only the latest revision")
  }

  @Test("A window with an older revision cannot overwrite newer strokes")
  func staleWindowIsRejected() async throws {
    let noteID = UUID()
    let windowA = InkStore(directory: noteDirectory(noteID))
    let windowB = InkStore(directory: noteDirectory(noteID))
    let copy = try await makeCopy(windowA, noteID: noteID)
    _ = try await makeCopy(windowB, noteID: noteID)

    try await windowA.save(Data("A1".utf8), for: copy.pageID(0), baseRevision: 0)
    try await windowA.save(Data("A2".utf8), for: copy.pageID(0), baseRevision: 1)
    await #expect(throws: InkStoreError.staleRevision(current: 2)) {
      try await windowB.save(Data("B from rev 1".utf8), for: copy.pageID(0), baseRevision: 1)
    }
    #expect(try await windowB.drawing(for: copy.pageID(0))?.drawing == Data("A2".utf8))
  }

  @Test("Pages beyond the copy are refused; nothing is cropped silently")
  func pagesAreKeptApart() async throws {
    let noteID = UUID()
    let store = InkStore(directory: noteDirectory(noteID))
    let copy = try await makeCopy(store, noteID: noteID, pages: 3)
    try await store.save(Data("p0".utf8), for: copy.pageID(0), baseRevision: 0)
    try await store.save(Data("p2".utf8), for: copy.pageID(2), baseRevision: 0)

    let all = try await store.drawings(of: copy)
    #expect(all.keys.sorted() == [0, 2])
    #expect(all[2]?.drawing == Data("p2".utf8))
    await #expect(throws: InkStoreError.wrongPage) {
      try await store.save(Data("p3".utf8), for: copy.pageID(3), baseRevision: 0)
    }
  }

  @Test("An unreadable manifest is never replaced by a new, empty working copy")
  func unreadableManifestIsKept() async throws {
    let noteID = UUID()
    let switches = FailureSwitches()
    let directory = noteDirectory(noteID)
    let store = InkStore(directory: directory, fileSystem: switches.fileSystem)
    let copy = try await makeCopy(store, noteID: noteID)
    try await store.save(Data("circle".utf8), for: copy.pageID(0), baseRevision: 0)
    let manifestURL = directory.appending(path: "manifest.json")
    let manifestBefore = try Data(contentsOf: manifestURL)

    // Reading the manifest fails (e.g. file protection, I/O error); writing still works.
    switches.failManifestReads = true
    await #expect(throws: InkStoreError.unreadable) {
      _ = try await store.openOrCreateWorkingCopy(
        noteID: noteID, document: pdf, pageCount: 1, pageSize: a4)
    }
    await #expect(throws: InkStoreError.unreadable) { _ = try await store.workingCopy() }
    #expect(try Data(contentsOf: manifestURL) == manifestBefore, "manifest untouched")

    // Access is back: the same copy and its drawing return.
    switches.failManifestReads = false
    #expect(try await store.workingCopy() == copy)
    #expect(try await store.drawing(for: copy.pageID(0))?.drawing == Data("circle".utf8))
  }

  @Test("No working copy yet: nothing to read, saving is refused")
  func noWorkingCopy() async throws {
    let noteID = UUID()
    let store = InkStore(directory: noteDirectory(noteID))
    #expect(try await store.workingCopy() == nil)
    let page = InkPageID(noteID: noteID, workingCopyID: UUID(), pageIndex: 0)
    await #expect(throws: InkStoreError.noWorkingCopy) {
      try await store.save(Data("x".utf8), for: page, baseRevision: 0)
    }
  }
}

/// Lets a test fail drawing or manifest writes on demand.
final class FailureSwitches: @unchecked Sendable {
  private let lock = NSLock()
  private var _failDrawingWrites = false
  private var _failManifestWrites = false
  private var _failManifestReads = false
  private var _failRecoveredWrites = false
  private var _failRecoveredReads = false
  private var _failRevisionWrites = false

  /// Only page revisions (`<note>/ink/*.drawing`), not copies in `recovered/`.
  var failRevisionWrites: Bool {
    get { lock.withLock { _failRevisionWrites } }
    set { lock.withLock { _failRevisionWrites = newValue } }
  }

  /// Only copies in `recovered/` (a full disk while keeping a drawing aside).
  var failRecoveredWrites: Bool {
    get { lock.withLock { _failRecoveredWrites } }
    set { lock.withLock { _failRecoveredWrites = newValue } }
  }

  /// A recovered copy that cannot be read (damaged file).
  var failRecoveredReads: Bool {
    get { lock.withLock { _failRecoveredReads } }
    set { lock.withLock { _failRecoveredReads = newValue } }
  }

  var failManifestReads: Bool {
    get { lock.withLock { _failManifestReads } }
    set { lock.withLock { _failManifestReads = newValue } }
  }

  var failDrawingWrites: Bool {
    get { lock.withLock { _failDrawingWrites } }
    set { lock.withLock { _failDrawingWrites = newValue } }
  }

  var failManifestWrites: Bool {
    get { lock.withLock { _failManifestWrites } }
    set { lock.withLock { _failManifestWrites = newValue } }
  }

  struct DiskFull: Error {}

  var fileSystem: InkFileSystem {
    let live = InkFileSystem.live
    return InkFileSystem(
      write: { [self] data, url in
        let isRecovered = url.deletingLastPathComponent().lastPathComponent == "recovered"
        if isRecovered, failRecoveredWrites { throw DiskFull() }
        if !isRecovered, url.pathExtension == "drawing", failRevisionWrites { throw DiskFull() }
        if url.pathExtension == "drawing", failDrawingWrites { throw DiskFull() }
        if url.lastPathComponent == "manifest.json", failManifestWrites { throw DiskFull() }
        try live.write(data, url)
      },
      read: { [self] url in
        let isRecovered = url.deletingLastPathComponent().lastPathComponent == "recovered"
        if isRecovered, failRecoveredReads { throw DiskFull() }
        if url.lastPathComponent == "manifest.json", failManifestReads { throw DiskFull() }
        return try live.read(url)
      },
      remove: live.remove, list: live.list, exists: live.exists)
  }
}
