import Core
import Foundation
import Observation
import Persistence
import ReaderKit
import os

/// Which notes the library shows.
enum LibraryFilter: Hashable {
  case all
  case favorites
  case folder(String)
}

/// State and actions of the library: list, filter, search, import, organize, delete.
@Observable
@MainActor
final class LibraryModel {
  private(set) var notes: [NoteSummary] = []
  private(set) var hasLoaded = false
  /// Shared notes are waiting in the inbox (damaged hand-off, unreadable content, a save
  /// that failed, an inbox that cannot be read). The library offers Try Again; the last
  /// pass decides, so a successful one clears it.
  private(set) var hasWaitingShares = false
  /// A Try Again is running; another tap starts nothing.
  private(set) var isRetryingShares = false
  /// The note being deleted: closing it is not "leaving a note" (`RatingPrompt`).
  private(set) var deletingID: UUID?
  /// A note is on its way from a link.
  private(set) var isReceivingLink = false
  @ObservationIgnored var loadSharedNote: @MainActor (SharedNoteLink) async throws -> Data = {
    try await SharedNoteLoader().load($0)
  }
  /// More ready-made notes, in builds for testers only.
  private(set) var trialNotes: [TrialNote] = []
  var searchText = ""
  var filter: LibraryFilter = .all

  private let dependencies: AppDependencies
  private let router: AppRouter

  init(dependencies: AppDependencies, router: AppRouter) {
    self.dependencies = dependencies
    self.router = router
  }

  /// Folder names in use, sorted the way people expect in their language.
  var folders: [String] {
    Set(notes.compactMap(\.folder)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  var visibleNotes: [NoteSummary] {
    let filtered: [NoteSummary]
    switch filter {
    case .all: filtered = notes
    case .favorites: filtered = notes.filter(\.isFavorite)
    case .folder(let name): filtered = notes.filter { $0.folder == name }
    }
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return filtered }
    return filtered.filter { $0.title.localizedStandardContains(query) }
  }

  var isSearchingWithoutResults: Bool {
    !searchText.isEmpty && visibleNotes.isEmpty
  }

  /// A filter is active but matches nothing (and the user is not searching).
  var isFilteredEmpty: Bool {
    filter != .all && searchText.isEmpty && visibleNotes.isEmpty
  }

  /// The note to go on with (notes are kept newest first).
  var lastOpenedNote: NoteSummary? { notes.first }

  func note(id: UUID?) -> NoteSummary? {
    id.flatMap { id in notes.first { $0.id == id } }
  }

  func note(for request: NoteRequests.Request) -> NoteSummary? {
    switch request {
    case .note(let id): note(id: id)
    case .last: lastOpenedNote
    case .link: nil
    }
  }

  /// The note a reminder, a search result or the shortcut asks for. The last one is known
  /// only once shared notes are in; at launch the list shows before that.
  func find(_ request: NoteRequests.Request) async -> (note: NoteSummary?, isCurrent: Bool) {
    if case .link(let link) = request { return (await receive(link), true) }
    if request != .last, let note = note(for: request) { return (note, true) }
    let isCurrent = await refresh()
    return (note(for: request), isCurrent)
  }

  // MARK: - Lifecycle

  /// First launch work: repair storage, load, pick up share-extension deliveries.
  func start() async {
    if let report = await dependencies.reconcileOnce(), report != ReconcileReport() {
      Logger.app.notice("Reconciled storage: \(String(describing: report), privacy: .public)")
    }
    // Notes that are here do not wait for those still to come in. An empty library does:
    // its first note may be waiting, and "No notes yet" would flash by.
    if let stored = try? await dependencies.repository.allNotes(), !stored.isEmpty {
      notes = stored
      hasLoaded = true
    }
    await refresh()
    await dependencies.loadInkMarks(for: notes.map(\.id))
    trialNotes = await TrialNote.all()
  }

  /// The note has handwriting on it (the pencil mark in its row).
  func hasHandwriting(_ note: NoteSummary) -> Bool {
    dependencies.inkMarks.noteIDs.contains(note.id)
  }

  /// A review reminder is still to come (the bell in its row).
  func hasReminder(_ note: NoteSummary) -> Bool {
    dependencies.reminders.nextDate(for: note.id) != nil
  }

  /// Imports pending share-extension deliveries, then reloads the list. Returns whether
  /// the list is up to date now.
  @discardableResult
  func refresh() async -> Bool {
    await processInbox()
    let isCurrent = await reload()
    await dependencies.reminders.refresh()
    return isCurrent
  }

  /// Returns whether the list is up to date now.
  @discardableResult
  func reload() async -> Bool {
    var isCurrent = true
    do {
      notes = try await dependencies.repository.allNotes()
      dependencies.searchIndex?.update(notes)
    } catch {
      isCurrent = false
      Logger.app.error("Loading notes failed: \(error.logCode, privacy: .public)")
    }
    hasLoaded = true
    return isCurrent
  }

  // MARK: - Import

  /// Imports a file and shows any error. The outcome tells the opened-files queue
  /// whether the file is done (saved, or never importable) or should be tried again.
  /// Once it is done, the copy "Open in" left in `Documents/Inbox` is removed; a file
  /// that will be tried again keeps it.
  @discardableResult
  func importFile(
    at url: URL, source: SourceKind, isLastTry: Bool = false
  ) async -> OpenedFileOutcome {
    var outcome = await loadAndSave(url, source: source)
    if outcome == .unreadable, isLastTry { outcome = .rejected }
    if outcome == .saved || outcome == .rejected, source == .openIn {
      await FileLoader.removeInboxCopy(url)
    }
    return outcome
  }

  private func loadAndSave(_ url: URL, source: SourceKind) async -> OpenedFileOutcome {
    let file: FileLoader.LoadedFile
    do {
      file = try await FileLoader.load(url, maxBytes: DocumentDecoder.defaultMaxBytes)
    } catch let error as CoreError {
      dependencies.usage.count { $0.failed(error) }
      router.present(UserFacingError(error))
      return .rejected
    } catch {
      // The file itself, not the space on the device and not its encoding.
      Logger.app.error("Opened file: \(error.logCode, privacy: .public)")
      router.present(.openFailure)
      return OpenedFileSource.readFailure(error)
    }
    return await save(
      ImportRequest(
        payload: .file(file.data, filename: file.name), source: source,
        fallbackEncodings: dependencies.fallbackEncodings))
  }

  /// Opens the bundled sample note in the app’s language (English fallback), adding it
  /// to the library the first time.
  func importSample() async {
    let language = Bundle.main.preferredLocalizations.first ?? "en"
    guard
      let url = Bundle.main.url(forResource: "sample-note-\(language)", withExtension: "html")
        ?? Bundle.main.url(forResource: "sample-note-en", withExtension: "html"),
      let file = try? await FileLoader.load(url, maxBytes: DocumentDecoder.defaultMaxBytes)
    else {
      router.present(.storageFailure)
      return
    }
    await addSample(file.data, id: Self.sampleDeliveryID)
  }

  /// Opens the bundled 3D heart the same way.
  func importHeart() async {
    guard let page = await HeartNote.page(in: Bundle.main.preferredLocalizations.first ?? "en")
    else {
      router.present(.storageFailure)
      return
    }
    await addSample(page, id: Self.heartDeliveryID)
  }

  func importTrial(_ note: TrialNote) async {
    guard
      let file = try? await FileLoader.load(note.url, maxBytes: DocumentDecoder.defaultMaxBytes)
    else {
      router.present(.storageFailure)
      return
    }
    await addSample(file.data, id: note.deliveryID)
  }

  /// A fixed delivery id: the importer maps it to one note, so tapping again (or twice
  /// quickly) opens the existing sample instead of adding copies. Deleted, it can
  /// be added again.
  private func addSample(_ page: Data, id: UUID) async {
    _ = await save(
      ImportRequest(payload: .file(page, filename: nil), source: .sample, deliveryID: id))
  }

  /// Stable ids of the bundled notes (any language: one of each per library).
  static let sampleDeliveryID = UUID(
    uuid: (
      0x5A, 0x3D, 0x1E, 0x00, 0x7C, 0x0B, 0x4F, 0x5E,
      0x9A, 0x11, 0x5A, 0x3B, 0x1E, 0x00, 0x00, 0x01
    ))
  static let heartDeliveryID = UUID(
    uuid: (
      0x5A, 0x3D, 0x1E, 0x00, 0x7C, 0x0B, 0x4F, 0x5E,
      0x9A, 0x11, 0x5A, 0x3B, 0x1E, 0x00, 0x00, 0x02
    ))

  /// The note behind a link: the one it already became, or fetched and added now.
  private func receive(_ link: SharedNoteLink) async -> NoteSummary? {
    isReceivingLink = true
    defer { isReceivingLink = false }
    if let note = try? await dependencies.repository.note(deliveryID: link.deliveryID) {
      await reload()
      return note
    }
    let page: Data
    do {
      page = try await loadSharedNote(link)
    } catch {
      Logger.app.error("Shared note: \(error.logCode, privacy: .public)")
      router.present((error as? CoreError).map { UserFacingError($0) } ?? .linkFailure)
      return nil
    }
    _ = await save(
      ImportRequest(
        payload: .file(page, filename: link.code + ".html"), source: .openIn,
        deliveryID: link.deliveryID))
    return nil
  }

  /// Returns whether the paste became a note (the sheet closes only then).
  func importPasted(_ text: String, from origin: UsageCounts.Origin = .pasted) async -> Bool {
    await save(ImportRequest(payload: .text(text), source: .paste), from: origin) == .saved
  }

  /// Content errors are permanent (shown, never retried); storage errors are temporary.
  private func save(
    _ request: ImportRequest, from origin: UsageCounts.Origin? = nil
  ) async -> OpenedFileOutcome {
    do {
      let note = try await dependencies.importer.importNote(request)
      await reload()
      router.selectedNoteID = note.id
      dependencies.usage.added(
        note, from: origin ?? UsageCounts.Origin(request.source), files: dependencies.files)
      return .saved
    } catch {
      switch error {
      case .content(let reason):
        dependencies.usage.count { $0.failed(reason) }
        router.present(UserFacingError(reason))
        return .rejected
      case .storage:
        dependencies.usage.count { $0.failedToStore() }
        router.present(.storageFailure)
        return .retryLater
      }
    }
  }

  private func processInbox() async {
    guard let processor = dependencies.inboxProcessor else { return }
    let result = await processor.process(fallbackEncodings: dependencies.fallbackEncodings)
    hasWaitingShares = result.hasWaitingDeliveries
    if result.hasWaitingDeliveries {
      let retry = result.retryLater
      let unreadable = result.unreadable
      Logger.app.error(
        "Shares waiting: \(retry, privacy: .public) retry, \(unreadable, privacy: .public) unreadable"
      )
      if result.inboxUnreadable { Logger.app.error("Share inbox cannot be listed") }
    }
    for note in result.imported {
      dependencies.usage.added(note, from: .received, files: dependencies.files)
    }
    for reason in result.rejected { dependencies.usage.count { $0.failed(reason) } }
    // The extension already said the note was sent; a permanent rejection must not vanish.
    if let reason = result.rejected.first {
      router.present(UserFacingError(reason))
    }
  }

  /// Try Again for waiting shared notes: one more `refresh()`. A second tap while it runs
  /// does nothing.
  func retryWaitingShares() async {
    guard !isRetryingShares else { return }
    isRetryingShares = true
    defer { isRetryingShares = false }
    await refresh()
  }

  // MARK: - Editing

  /// Puts a note into a folder (trimmed name) or out of all folders (`nil`/empty).
  func move(_ note: NoteSummary, to folder: String?) async throws {
    let name = folder?.trimmingCharacters(in: .whitespacesAndNewlines)
    let target = (name?.isEmpty ?? true) ? nil : name
    let limit = dependencies.pro.canUseProFeatures ? nil : 3
    try await dependencies.repository.update(id: note.id, .folder(target, limit: limit))
    await reload()
    if case .folder(let current) = filter, !folders.contains(current) { filter = .all }
  }

  /// The name in the library only; the note's own file is never changed. An empty name
  /// keeps the one it has.
  func rename(_ note: NoteSummary, to title: String) async {
    let title = String(
      title.trimmingCharacters(in: .whitespacesAndNewlines)
        .prefix(DocumentInspector.maxTitleLength))
    guard !title.isEmpty, title != note.title else { return }
    do {
      try await dependencies.repository.update(id: note.id, .title(title))
      await dependencies.reminders.rename(noteID: note.id, title: title)
    } catch {
      Logger.app.error("Rename failed: \(error.logCode, privacy: .public)")
      router.present(.storageFailure)
    }
    await reload()
  }

  func toggleFavorite(_ note: NoteSummary) async {
    do {
      try await dependencies.repository.update(id: note.id, .favorite(!note.isFavorite))
    } catch {
      Logger.app.error("Favorite failed: \(error.logCode, privacy: .public)")
      router.present(.storageFailure)
    }
    await reload()
  }

  /// Notes were deleted or completed, maybe in another window: close them here too.
  func leave(_ ids: Set<UUID>) async {
    if let id = router.selectedNoteID, ids.contains(id) { router.selectedNoteID = nil }
    await reload()
  }

  /// Deletes the note with its handwriting and answers, for good. The screen asks first.
  func delete(_ id: UUID) async {
    deletingID = id
    defer { deletingID = nil }
    // Close the reader first: its web data store cannot be removed while in use.
    if router.selectedNoteID == id { router.selectedNoteID = nil }
    do {
      try await dependencies.delete(id)
    } catch {
      // Still in the library, so its quiz answers stay too.
      Logger.app.error("Delete failed: \(error.logCode, privacy: .public)")
      await reload()
      router.present(.deleteFailure)
      return
    }
    await reload()
    try? await Task.sleep(for: .milliseconds(300))
    do {
      try await NoteWebData.remove(for: id)
    } catch {
      // The next launch tries again (`AppDependencies.removeLeftoverAnswers`).
      Logger.app.error("Answers stay for now: \(error.logCode, privacy: .public)")
    }
  }
}
