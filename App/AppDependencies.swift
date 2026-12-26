import Core
import Foundation
import PencilKit
import Persistence
import ReaderKit
import SwiftData
import os

/// Builds and holds the app's services. Screens receive it through their initializers;
/// previews and UI tests use `inMemory()` (docs/13 §2).
@MainActor
final class AppDependencies {
  let repository: any NoteRepository
  let files: NoteFileStore
  let importer: ImportService
  let deleter: NoteDeleter
  let reconciler: Reconciler
  let backup: LibraryBackup
  let inbox: InboxService?
  let pro: ProStore
  /// One lock for every import, delete and reconciliation in the process (all windows).
  let storageLock = StorageLock()
  private var reconciliation: Task<ReconcileReport?, Never>?
  /// One ink session per open note, shared by all windows (Phase 1P).
  private var inkSessions: [UUID: InkSession] = [:]
  let inkMarks = InkMarks()
  let deletedNotes = NoteSignal()
  /// Notes that got their page or handwriting back from a backup.
  let completedNotes = NoteSignal()
  let reminders: ReviewReminders
  let usage: UsageLog
  /// Nil for throwaway storage: tests and previews leave nothing in the system's search.
  let searchIndex: NoteSearchIndex?

  init(
    repository: any NoteRepository, files: NoteFileStore, inbox: InboxService?,
    pro: ProStore, reminders: ReviewReminders, usage: UsageLog = UsageLog(),
    searchIndex: NoteSearchIndex? = nil
  ) {
    self.repository = repository
    self.files = files
    self.inbox = inbox
    self.pro = pro
    self.reminders = reminders
    self.usage = usage
    self.searchIndex = searchIndex
    importer = ImportService(repository: repository, files: files, lock: storageLock)
    deleter = NoteDeleter(repository: repository, files: files, lock: storageLock)
    reconciler = Reconciler(
      repository: repository, files: files, lock: storageLock,
      fallbackEncodings: DocumentDecoder.legacyFallbacks(
        forLanguageCode: Locale.current.language.languageCode?.identifier))
    backup = LibraryBackup(repository: repository, files: files, lock: storageLock)
    pro.onOffer = { [usage] wasBought in
      usage.count { if wasBought { $0.boughtPro() } else { $0.showedPro() } }
    }
  }

  /// Launch reconciliation, once per process: a second iPad window waits for the first
  /// run instead of starting another one (review finding 3).
  func reconcileOnce() async -> ReconcileReport? {
    if let reconciliation { return await reconciliation.value }
    let reconciler = self.reconciler
    let task = Task<ReconcileReport?, Never> {
      do {
        return try await reconciler.run()
      } catch {
        Logger.app.error("Reconcile failed: \(error.logCode, privacy: .public)")
        return nil
      }
    }
    reconciliation = task
    return await task.value
  }

  /// Removes the quiz answers of deleted notes that could not go with the note (its page
  /// was still closing). Only for the real library, after it was repaired: a note that is
  /// in the library or has files on disk keeps its answers.
  private func removeLeftoverAnswers() async {
    guard await reconcileOnce() != nil else { return }
    // Asked first, so a note added meanwhile is never among them.
    let stored = await NoteWebData.storedIDs()
    guard !stored.isEmpty, let known = try? await repository.allIDs(),
      let onDisk = try? files.storedIDs()
    else { return }
    for id in Set(stored).subtracting(known).subtracting(onDisk) {
      do {
        // Again, right before it goes: a shared note can come back with its old id.
        guard try await repository.note(id: id) == nil else { continue }
        try await NoteWebData.remove(for: id)
      } catch {
        Logger.app.error("Leftover answers: \(error.logCode, privacy: .public)")
      }
    }
  }

  /// The ink of a note, shared by every window that shows it, so two windows never
  /// save over each other.
  func inkSession(for noteID: UUID) -> InkSession {
    if let session = inkSessions[noteID] { return session }
    let session = InkSession(noteID: noteID, store: inkStore(for: noteID))
    session.onHasWritingChange = { [inkMarks, usage] hasWriting in
      inkMarks.set(hasWriting, for: noteID)
      if hasWriting { usage.count { $0.wrote(on: noteID) } }
    }
    inkSessions[noteID] = session
    return session
  }

  /// The session of a note that was opened, without making one.
  func openInkSession(for noteID: UUID) -> InkSession? { inkSessions[noteID] }

  private func inkStore(for noteID: UUID) -> InkStore {
    let original = files.originalURL(for: noteID).path(percentEncoded: false)
    return InkStore(
      directory: files.inkDirectory(for: noteID), fileSystem: UITestInkSeed.disk(),
      isBlank: PKDrawing.isBlank,
      isReadable: { (try? PKDrawing(data: $0)) != nil },
      noteExists: { FileManager.default.fileExists(atPath: original) })
  }

  /// Marks the notes that have handwriting on disk. A note that is open knows better
  /// than an earlier read, so its session decides. Ink that cannot be read is still
  /// there: the note keeps its mark.
  func loadInkMarks(for noteIDs: [UUID]) async {
    var written = Set<UUID>()
    for id in noteIDs {
      let hasWriting = (try? await !inkStore(for: id).writtenPages().isEmpty) ?? true
      if hasWriting { written.insert(id) }
    }
    for id in noteIDs {
      guard let session = inkSessions[id], session.loadState == .loaded else { continue }
      if session.lastWrittenPage != nil { written.insert(id) } else { written.remove(id) }
    }
    inkMarks.set(noteIDs, written: written)
  }

  /// Deletes a note for good. Its ink session stops saving first, and is only closed once
  /// the note is gone: if deleting fails, the note keeps its writing and goes on saving.
  /// Should its files be gone all the same, saving would bring back a folder with ink and
  /// no note, so then the session is closed.
  func delete(_ noteID: UUID) async throws {
    let session = inkSessions[noteID]
    await session?.pauseSaving()
    do {
      try await deleter.delete(id: noteID)
    } catch {
      let original = files.originalURL(for: noteID).path(percentEncoded: false)
      if FileManager.default.fileExists(atPath: original) {
        session?.resumeSaving()
      } else {
        closeInkSession(for: noteID)
      }
      throw error
    }
    closeInkSession(for: noteID)
    reminders.remove(noteID: noteID)
    usage.count { $0.forget(noteID) }
    deletedNotes.announce([noteID])
  }

  /// Writes every open note's last strokes to disk.
  func flushInk() async {
    for session in inkSessions.values { await session.flush() }
  }

  /// Notes came back from a backup. One that was here without its handwriting may have a
  /// session that knows of none. It is closed, and every window that shows the note leaves
  /// it: a closed session saves nothing. Opened again, the note reads it from disk.
  func notesWereRestored(added: [UUID], completed: Set<UUID>) async {
    for id in completed { closeInkSession(for: id) }
    if !completed.isEmpty { completedNotes.announce(completed) }
    await loadInkMarks(for: added + completed)
  }

  private func closeInkSession(for noteID: UUID) {
    inkSessions.removeValue(forKey: noteID)?.close()
    inkMarks.set(false, for: noteID)
  }

  var inboxProcessor: InboxProcessor? {
    inbox.map { InboxProcessor(inbox: $0, importer: importer) }
  }

  /// The library for this launch, opened by `LibraryOpener` (at launch and on Try Again).
  /// UI tests get throwaway storage; `-UITestStoreFailsOnce` makes the first attempt fail
  /// the way a real store can.
  static func open() throws -> AppDependencies {
    if UITestSupport.isInMemory {
      if UITestSupport.takeStoreFailure() { throw StoreUnavailable() }
      return .inMemory(
        UITestSupport.seededNotes, pro: .fromBundle(), inbox: UITestInbox.make(),
        reminders: UITestReminders.make())
    }
    return try live()
  }

  struct StoreUnavailable: Error {}

  /// The real store in Application Support and the App Group inbox. Throws when it cannot
  /// be opened: there is no fallback to throwaway storage, where notes would look saved
  /// and be gone after the next launch.
  static func live() throws -> AppDependencies {
    let pro = ProStore.fromBundle()
    do {
      // Creates Application Support first; SwiftData's default store lives there.
      let files = try NoteFileStore.applicationSupport()
      let container = try ModelContainer.notes()
      Task { await PDFExportLocation.removeOld() }
      let groupID = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String
      let dependencies = AppDependencies(
        repository: SwiftDataNoteRepository.make(container: container),
        files: files,
        inbox: groupID.flatMap(InboxService.appGroup),
        pro: pro,
        reminders: ReviewReminders(center: SystemReminderCenter()),
        usage: UsageLog(defaults: .standard),
        searchIndex: NoteSearchIndex(index: SystemSearchIndex())
      )
      Task { await dependencies.removeLeftoverAnswers() }
      return dependencies
    } catch {
      Logger.app.fault("Note store unavailable: \(error.logCode, privacy: .public)")
      throw error
    }
  }

  /// Throwaway storage for previews and UI tests. Never used for real notes.
  /// Seeded notes get a minimal document on disk, so launch reconciliation keeps them and
  /// they open in the reader.
  static func inMemory(
    _ notes: [NoteSummary] = [], pro: ProStore? = nil, inbox: InboxService? = nil,
    reminders: ReviewReminders? = nil
  ) -> AppDependencies {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "InMemory-\(UUID().uuidString)", directoryHint: .isDirectory)
    let files = NoteFileStore(root: root)
    for note in notes {
      let html = "<!DOCTYPE html><html><head><title></title></head><body></body></html>"
      try? files.create(
        id: note.id, original: Data(html.utf8), render: SandboxPreparer.prepare(html),
        meta: NoteMeta(note, deliveryID: nil))
    }
    return AppDependencies(
      repository: InMemoryNoteRepository(notes), files: files, inbox: inbox,
      pro: pro ?? ProStore(isEnabled: false),
      reminders: reminders ?? ReviewReminders(center: SystemReminderCenter()))
  }

  /// Legacy encodings to try for undeclared files, from the user's language.
  var fallbackEncodings: [String.Encoding] {
    DocumentDecoder.legacyFallbacks(
      forLanguageCode: Locale.current.language.languageCode?.identifier)
  }
}

extension Error {
  /// Domain and code only, for errors whose description could name a user's note.
  var logCode: String {
    let error = self as NSError
    return "\(error.domain) \(error.code)"
  }
}

extension Logger {
  static let app = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "HTMLAIViewer", category: "App")
}
