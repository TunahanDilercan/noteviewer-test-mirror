import Foundation
import Observation

/// The ink of one note while it is open, shared by every window showing that note, so
/// two windows of the app never race each other.
///
/// Each finished stroke updates the page here and queues an automatic save; saves run
/// one at a time in `InkStore`. Nothing the user drew is dropped:
/// - A failed save keeps the drawing in memory (`.failed`) until `retry()`.
/// - A conflict (someone saved a newer revision, e.g. another process) keeps the user's
///   drawing on screen and on disk as a recovered copy, keeps the newer revision on
///   disk, and waits for `keepMine(page:)` or `useOther(page:)` (`.conflict`).
/// - "Saved" is only reported when every page is on disk with no open conflict.
/// - Recovered copies outlive the app; `restoreRecovered(page:)` brings one back onto
///   the same working copy, keeping what was on the page as another recovered copy.
/// - A page has one decision at a time: a second tap, or the other window choosing
///   too, is ignored while the first is still writing.
@Observable
@MainActor
public final class InkSession {
  public enum LoadState: Equatable, Sendable {
    case notLoaded
    case loading
    case loaded
    /// Stored ink exists but could not be read. Nothing was created over it.
    case failed
  }

  /// Outcome of `restoreRecovered(page:)`.
  public enum RestoreResult: Equatable, Sendable {
    case restored
    /// On screen and editable, but saving it failed (`saveState == .failed`, Try
    /// Again). Not a success: the recovered copy and the drawing it replaced both stay
    /// on disk, and the last good revision is unchanged.
    case notSaved
    /// No recovered copy for the page (or the page is busy with another decision).
    case nothingToRestore
    /// The recovered copy cannot be read. Nothing changed.
    case unreadable
    /// What is on the page now could not be kept aside. Nothing changed.
    case failed
  }

  public enum SaveState: Equatable, Sendable {
    case idle
    case saving
    case saved
    case failed
    case conflict
  }

  /// Both versions of a conflicted page.
  struct Conflict: Equatable {
    var stored: InkPageSnapshot
    /// The user's latest drawing of the page (it keeps changing while they write).
    var local: Data
    /// The version already kept on disk as a recovered copy.
    var recovered: Data
  }

  public let noteID: UUID
  private let store: InkStore

  public private(set) var loadState: LoadState = .notLoaded
  public private(set) var workingCopy: InkWorkingCopy?
  public private(set) var documentURL: URL?
  public private(set) var saveState: SaveState = .idle
  /// Pages waiting for the user to choose a version.
  public private(set) var conflictedPages: Set<Int> = []
  /// Grows whenever a page's drawing changes (stroke, load, other version): lets views
  /// observe drawings, which are kept out of observation themselves.
  public private(set) var changeCount = 0
  /// Pages with recovered drawings on disk ("Recover Drawing").
  public private(set) var recoveredPages: Set<Int> = []
  /// Pages with saved writing, the page written last at the end.
  public private(set) var writtenPages: [Int] = [] {
    didSet {
      guard oldValue.isEmpty != writtenPages.isEmpty, !isClosed else { return }
      onHasWritingChange?(!writtenPages.isEmpty)
    }
  }
  /// Where the note opens when it has writing.
  public var lastWrittenPage: Int? { writtenPages.last }
  /// The note got its first writing (true) or lost its last (false).
  @ObservationIgnored public var onHasWritingChange: (@MainActor (Bool) -> Void)?

  /// What is on screen per page, in page points, saved or not.
  @ObservationIgnored private var drawings: [Int: Data] = [:]
  @ObservationIgnored private var revisions: [Int: Int] = [:]
  /// Newest unsaved drawing per page.
  @ObservationIgnored private var pending: [Int: Data] = [:]
  /// Pages in the order they were last changed; saved in this order, so the page saved
  /// last is the page written last.
  @ObservationIgnored private var changeOrder: [Int] = []
  @ObservationIgnored private var conflicts: [Int: Conflict] = [:]
  @ObservationIgnored private var saveTask: Task<Void, Never>?
  @ObservationIgnored private var loadTask: Task<Void, Never>?
  @ObservationIgnored private var listeners: [UUID: (Int, Data) -> Void] = [:]
  @ObservationIgnored private var isClosed = false
  @ObservationIgnored private var isPaused = false
  /// Pages with a conflict choice or a restore in progress.
  @ObservationIgnored private var resolving: Set<Int> = []
  /// Test seam: runs after a newer revision was read during a conflict, before the
  /// session decides, so tests can draw "while the disk is being read".
  @ObservationIgnored var afterReadingNewerRevision: (@MainActor () async -> Void)?
  /// Test seam: runs after each recovered copy is written, so tests can draw (or
  /// choose again) "while the copy is being written", without waiting a fixed time.
  @ObservationIgnored var afterKeepingRecovered: (@MainActor () async -> Void)?

  public init(noteID: UUID, store: InkStore) {
    self.noteID = noteID
    self.store = store
  }

  public var hasUnsavedChanges: Bool { !pending.isEmpty }

  // MARK: - Loading

  /// Reads the working copy and its drawings. After a failure, calling it again reads
  /// again; once loaded it does nothing. Concurrent callers share one read.
  public func load() async {
    if loadState == .loaded { return }
    if let loadTask { return await loadTask.value }
    loadState = .loading
    let task = Task { await self.read() }
    loadTask = task
    await task.value
    loadTask = nil
  }

  private func read() async {
    do throws(InkStoreError) {
      guard let copy = try await store.workingCopy() else {
        loadState = .loaded
        return
      }
      let snapshots = try await store.drawings(of: copy)
      try await store.removeUnreferencedFiles()
      recoveredPages = await store.pagesWithRecoveredCopies(of: copy)
      writtenPages = try await store.writtenPages()
      adopt(copy)
      for (page, snapshot) in snapshots where pending[page] == nil {
        drawings[page] = snapshot.drawing
        revisions[page] = snapshot.revision
      }
      changeCount += 1
      loadState = .loaded
    } catch {
      loadState = .failed
    }
  }

  /// Stores the fixed-layout document the first time the user writes on the note.
  /// Only after a successful `load()` that found no copy.
  public func createWorkingCopy(
    document: Data, pageCount: Int, pageSize: InkSize
  ) async throws(InkStoreError) {
    guard loadState == .loaded else { throw .unreadable }
    let copy = try await store.openOrCreateWorkingCopy(
      noteID: noteID, document: document, pageCount: pageCount, pageSize: pageSize)
    adopt(copy)
  }

  private func adopt(_ copy: InkWorkingCopy) {
    workingCopy = copy
    documentURL = store.documentURL(for: copy)
  }

  // MARK: - Drawing

  public func drawing(page: Int) -> Data? { drawings[page] }

  /// A canvas finished a stroke (or erased): show it in other windows and save it.
  public func update(page: Int, drawing: Data, from origin: UUID) {
    guard !isClosed, drawings[page] != drawing else { return }
    drawings[page] = drawing
    queue(page: page, drawing: drawing)
    conflicts[page]?.local = drawing
    changeCount += 1
    notify(page: page, drawing: drawing, except: origin)
    scheduleSave()
  }

  public func addListener(_ id: UUID, _ handler: @escaping (Int, Data) -> Void) {
    listeners[id] = handler
  }

  public func removeListener(_ id: UUID) {
    listeners[id] = nil
  }

  private func notify(page: Int, drawing: Data, except origin: UUID?) {
    for (id, handler) in listeners where id != origin { handler(page, drawing) }
  }

  // MARK: - Conflicts

  /// Saves the user's version over the newer one. The newer one is kept as a
  /// recovered copy first, so neither is lost.
  public func keepMine(page: Int) async {
    guard let conflict = conflicts[page], let copy = workingCopy,
      resolving.insert(page).inserted
    else { return }
    defer { resolving.remove(page) }
    do throws(InkStoreError) {
      try await store.keepRecovered(conflict.stored.drawing, for: copy.pageID(page))
    } catch {
      saveState = .failed
      return
    }
    recoveredPages.insert(page)
    revisions[page] = conflict.stored.revision
    queue(page: page, drawing: drawings[page] ?? conflict.local)
    resolve(page)
  }

  /// Shows the newer version. Before it replaces the page, the user's latest drawing
  /// is on disk as a recovered copy, including strokes made while that copy was being
  /// written. If writing fails, nothing changes: the conflict stays open, the screen
  /// and the unsaved drawing stay as they are, and the newer version stays on disk.
  public func useOther(page: Int) async {
    guard conflicts[page] != nil, let copy = workingCopy, resolving.insert(page).inserted
    else { return }
    defer { resolving.remove(page) }
    let kept = await keepLatest(page: page, copy: copy, onDisk: conflicts[page]?.recovered)
    if let onDisk = kept.onDisk { conflicts[page]?.recovered = onDisk }
    guard kept.isCurrent, let conflict = conflicts[page] else {
      saveState = .failed
      return
    }
    // No suspension from the check above to here: no stroke can slip in between.
    revisions[page] = conflict.stored.revision
    drawings[page] = conflict.stored.drawing
    pending[page] = nil
    changeCount += 1
    notify(page: page, drawing: conflict.stored.drawing, except: nil)
    resolve(page)
    await refreshWrittenPages()
  }

  /// Writes the page's on-screen drawing as a recovered copy, and again while the user
  /// keeps drawing during the write, until the newest copy on disk is what is on
  /// screen. `onDisk` is a version already kept. Returns the newest kept version and
  /// whether it is the on-screen one (false: a write failed).
  private func keepLatest(
    page: Int, copy: InkWorkingCopy, onDisk: Data?
  ) async -> (isCurrent: Bool, onDisk: Data?) {
    var kept = onDisk
    while let latest = drawings[page], latest != kept {
      do throws(InkStoreError) {
        try await store.keepRecovered(latest, for: copy.pageID(page))
      } catch {
        return (false, kept)
      }
      kept = latest
      recoveredPages.insert(page)
      await afterKeepingRecovered?()
    }
    return (true, kept)
  }

  private func resolve(_ page: Int) {
    conflicts[page] = nil
    conflictedPages = Set(conflicts.keys)
    saveState = .idle
    scheduleSave()
    if saveTask == nil { finishSaving() }
  }

  // MARK: - Recovered drawings

  /// Brings back the page's newest recovered drawing, on the same working copy, as an
  /// editable drawing. What is on the page now is kept as a recovered copy first, so
  /// nothing is lost and the restore can be undone the same way. The restored drawing
  /// is saved as the page's new revision; its copy is removed only after that save.
  public func restoreRecovered(page: Int) async -> RestoreResult {
    guard loadState == .loaded, let copy = workingCopy, conflicts[page] == nil,
      resolving.insert(page).inserted
    else { return .nothingToRestore }
    defer { resolving.remove(page) }
    guard let newest = await store.recoveredCopies(for: copy.pageID(page)).last else {
      recoveredPages.remove(page)
      return .nothingToRestore
    }
    let restored: Data
    do throws(InkStoreError) {
      restored = try await store.recoveredDrawing(newest)
    } catch {
      return .unreadable
    }
    let kept = await keepLatest(page: page, copy: copy, onDisk: restored)
    guard kept.isCurrent, conflicts[page] == nil else { return .failed }
    drawings[page] = restored
    queue(page: page, drawing: restored)
    changeCount += 1
    notify(page: page, drawing: restored, except: nil)
    await flush()
    let isSaved = pending[page] == nil && conflicts[page] == nil && saveState != .failed
    if isSaved { try? await store.removeRecovered(newest) }
    recoveredPages = await store.pagesWithRecoveredCopies(of: copy)
    return isSaved ? .restored : .notSaved
  }

  /// Lists recovered copies on disk again (they can be added by another writer).
  public func refreshRecoveredPages() async {
    guard let copy = workingCopy else { return }
    recoveredPages = await store.pagesWithRecoveredCopies(of: copy)
  }

  // MARK: - Saving

  /// Saves again after a failure (also happens with the next stroke).
  public func retry() {
    scheduleSave()
  }

  /// Waits until everything that can be saved is saved (or a save failed).
  public func flush() async {
    scheduleSave()
    await saveTask?.value
  }

  /// The note is about to be deleted: once this returns nothing is written into its
  /// folder. Strokes are kept in memory, in case the note stays (`resumeSaving`).
  public func pauseSaving() async {
    isPaused = true
    await saveTask?.value
  }

  /// The note could not be deleted: saves what was drawn meanwhile.
  public func resumeSaving() {
    isPaused = false
    scheduleSave()
  }

  /// The note was deleted: drop unsaved ink instead of writing into a removed folder.
  public func close() {
    isClosed = true
    pending.removeAll()
    conflicts.removeAll()
    listeners.removeAll()
  }

  private func refreshWrittenPages() async {
    if let written = try? await store.writtenPages() { writtenPages = written }
  }

  private func queue(page: Int, drawing: Data) {
    pending[page] = drawing
    changeOrder.removeAll { $0 == page }
    changeOrder.append(page)
  }

  private var nextSavablePage: Int? {
    changeOrder.first { pending[$0] != nil && conflicts[$0] == nil }
  }

  private func scheduleSave() {
    guard saveTask == nil, nextSavablePage != nil, !isClosed, !isPaused else { return }
    saveState = .saving
    saveTask = Task { await self.savePending() }
  }

  private func savePending() async {
    defer { saveTask = nil }
    while !isPaused, let page = nextSavablePage, let data = pending[page], let copy = workingCopy {
      let base = revisions[page] ?? 0
      do throws(InkStoreError) {
        revisions[page] = try await store.save(data, for: copy.pageID(page), baseRevision: base)
        if pending[page] == data { pending[page] = nil }
        // Still inside the loop: a stroke made during this read is saved next.
        await refreshWrittenPages()
      } catch .staleRevision {
        guard await openConflict(page: page, copy: copy) else { return }
      } catch {
        saveState = .failed
        return
      }
    }
    finishSaving()
  }

  /// Someone saved a newer revision first. Keeps both: the newer one stays on disk,
  /// the user's drawing (including strokes made while reading) stays on screen and is
  /// written to disk as a recovered copy. Returns false when that is not possible.
  private func openConflict(page: Int, copy: InkWorkingCopy) async -> Bool {
    let pageID = copy.pageID(page)
    guard let stored = try? await store.drawing(for: pageID) else {
      saveState = .failed
      return false
    }
    await afterReadingNewerRevision?()
    // Read pending only now: a stroke made during the read must not be dropped.
    guard let local = pending[page] else { return true }
    do throws(InkStoreError) {
      try await store.keepRecovered(local, for: pageID)
    } catch {
      saveState = .failed
      return false
    }
    conflicts[page] = Conflict(stored: stored, local: pending[page] ?? local, recovered: local)
    conflictedPages = Set(conflicts.keys)
    recoveredPages.insert(page)
    return true
  }

  private func finishSaving() {
    guard !isClosed else { return }
    if !conflicts.isEmpty {
      saveState = .conflict
    } else if pending.isEmpty {
      saveState = .saved
    }
  }
}
