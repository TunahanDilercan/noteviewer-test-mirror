import Core
import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

@MainActor
@Suite("LibraryModel")
struct LibraryModelTests {
  private func makeModel(_ notes: [NoteSummary]) async -> LibraryModel {
    let model = LibraryModel(dependencies: .inMemory(notes), router: AppRouter())
    await model.reload()
    return model
  }

  private func note(
    _ title: String, folder: String? = nil, favorite: Bool = false
  )
    -> NoteSummary
  {
    NoteSummary(title: title, source: .paste, byteSize: 1, isFavorite: favorite, folder: folder)
  }

  @Test("Filters by favorites and folders, then by search text")
  func filtering() async {
    let model = await makeModel([
      note("Mitosis", folder: "Biology", favorite: true),
      note("Meiosis", folder: "Biology"),
      note("Ottoman Empire", folder: "History"),
      note("Derivatives"),
    ])
    #expect(model.folders == ["Biology", "History"])

    model.filter = .favorites
    #expect(model.visibleNotes.map(\.title) == ["Mitosis"])

    model.filter = .folder("Biology")
    #expect(Set(model.visibleNotes.map(\.title)) == ["Mitosis", "Meiosis"])

    model.searchText = "mei"
    #expect(model.visibleNotes.map(\.title) == ["Meiosis"])
  }

  @Test("Moving the last note out of a folder resets the filter")
  func moveOutOfFolder() async throws {
    let only = note("Ottoman Empire", folder: "History")
    let model = await makeModel([only, note("Derivatives")])
    model.filter = .folder("History")

    try await model.move(only, to: "   ")
    #expect(model.folders.isEmpty)
    #expect(model.filter == .all)

    let moved = try #require(model.notes.first { $0.id == only.id })
    try await model.move(moved, to: " Tarih ")
    #expect(model.folders == ["Tarih"])
  }

  @Test("An active filter with no matches is reported as filtered-empty")
  func filteredEmpty() async {
    let model = await makeModel([note("Derivatives")])
    model.filter = .favorites
    #expect(model.isFilteredEmpty)
    #expect(!model.isSearchingWithoutResults)
  }

  @Test("A fourth folder is blocked, with existing folders and replacement still available")
  func freeFolderLimit() async throws {
    let first = note("One", folder: "A")
    let second = note("Two", folder: "B")
    let third = note("Three", folder: "C")
    let extra = note("Four")
    let model = LibraryModel(
      dependencies: .inMemory([first, second, third, extra], pro: ProStore(isEnabled: true)),
      router: AppRouter())
    await model.reload()

    await #expect(throws: FolderLimitError.reached) {
      try await model.move(extra, to: "D")
    }
    #expect(model.folders == ["A", "B", "C"])

    try await model.move(first, to: "D")
    try await model.move(extra, to: "D")
    #expect(model.folders == ["B", "C", "D"])
    #expect(model.note(id: extra.id)?.folder == "D")
  }

  @Test("Two windows creating folders at once cannot exceed the free limit")
  func concurrentFolderCreation() async throws {
    let notes = [
      note("One", folder: "A"), note("Two", folder: "B"), note("Three"), note("Four"),
    ]
    let dependencies = AppDependencies.inMemory(notes, pro: ProStore(isEnabled: true))
    let firstWindow = LibraryModel(dependencies: dependencies, router: AppRouter())
    let secondWindow = LibraryModel(dependencies: dependencies, router: AppRouter())
    await firstWindow.reload()
    await secondWindow.reload()

    async let first = attempt(firstWindow, notes[2], to: "X")
    async let second = attempt(secondWindow, notes[3], to: "Y")
    let results = await [first, second]

    #expect(results.filter { $0 }.count == 1)
    await firstWindow.reload()
    #expect(firstWindow.folders.count == 3)
  }

  @Test("A new name is trimmed, kept and searchable; an empty one changes nothing")
  func rename() async throws {
    let untouched = note("Derivatives")
    let named = note("Document")
    let model = await makeModel([named, untouched])

    await model.rename(named, to: "  Mitosis\n")
    #expect(Set(model.notes.map(\.title)) == ["Mitosis", "Derivatives"])
    model.searchText = "mito"
    #expect(model.visibleNotes.map(\.id) == [named.id])

    let renamed = try #require(model.note(id: named.id))
    await model.rename(renamed, to: "   ")
    #expect(model.note(id: named.id)?.title == "Mitosis")

    await model.rename(renamed, to: String(repeating: "a", count: 500))
    #expect(model.note(id: named.id)?.title.count == DocumentInspector.maxTitleLength)
  }

  @Test("A name that could not be saved is not shown, and the user is told")
  func failedRename() async {
    let kept = note("Document")
    let working = AppDependencies.inMemory([kept])
    let router = AppRouter()
    let model = LibraryModel(
      dependencies: AppDependencies(
        repository: ReadOnlyRepository(notes: [kept]), files: working.files, inbox: nil,
        pro: working.pro, reminders: working.reminders),
      router: router)
    await model.reload()

    await model.rename(kept, to: "Mitosis")
    #expect(router.presentedError != nil)
    #expect(model.notes.map(\.title) == ["Document"])
  }

  @Test("A star that could not be saved is not shown, and the user is told")
  func failedFavorite() async throws {
    let plain = note("Mitosis")
    let working = AppDependencies.inMemory([plain])
    let dependencies = AppDependencies(
      repository: ReadOnlyRepository(notes: [plain]), files: working.files, inbox: nil,
      pro: working.pro, reminders: working.reminders)
    let router = AppRouter()
    let model = LibraryModel(dependencies: dependencies, router: router)
    await model.reload()

    await model.toggleFavorite(plain)
    #expect(router.presentedError != nil)
    #expect(model.notes.map(\.isFavorite) == [false])
  }

  @Test("A note that cannot be deleted stays, and the user is told")
  func failedDelete() async throws {
    let kept = note("Mitosis")
    let dependencies = AppDependencies.inMemory([kept])
    let router = AppRouter()
    let model = LibraryModel(dependencies: dependencies, router: router)
    await model.reload()
    // A file where the trash folder belongs: moving the note there fails.
    let trash = dependencies.files.root.appending(path: ".trash")
    try Data().write(to: trash)
    dependencies.inkMarks.set(true, for: kept.id)
    let session = dependencies.inkSession(for: kept.id)

    await model.delete(kept.id)
    #expect(model.notes.map(\.id) == [kept.id])
    #expect(router.presentedError != nil)
    #expect(try !dependencies.files.original(id: kept.id).isEmpty)
    #expect(dependencies.inkMarks.noteIDs == [kept.id], "still marked as written on")
    #expect(dependencies.inkSession(for: kept.id) === session, "other windows keep their ink")

    router.presentedError = nil
    try FileManager.default.removeItem(at: trash)
    await model.delete(kept.id)
    #expect(model.notes.isEmpty)
    #expect(router.presentedError == nil)
  }

  @Test("A note deleted in one window closes in the other")
  func deleteClosesOtherWindow() async throws {
    let shared = note("Mitosis")
    let dependencies = AppDependencies.inMemory([shared])
    let first = LibraryModel(dependencies: dependencies, router: AppRouter())
    let otherRouter = AppRouter()
    let other = LibraryModel(dependencies: dependencies, router: otherRouter)
    await other.reload()
    otherRouter.selectedNoteID = shared.id

    await first.delete(shared.id)
    // `LibraryScreen` hands every window the latest deletion.
    let deletion = try #require(dependencies.deletedNotes.latest)
    await other.noteWasDeleted(deletion.noteID)
    #expect(otherRouter.selectedNoteID == nil)
    #expect(other.notes.isEmpty)

    let ink = dependencies.inkSession(for: shared.id)
    await ink.load()
    await #expect(throws: InkStoreError.writeFailed) {
      try await ink.createWorkingCopy(
        document: Data("%PDF".utf8), pageCount: 1, pageSize: InkSize(width: 1, height: 1))
    }
  }

  private func attempt(
    _ model: LibraryModel, _ note: NoteSummary, to folder: String
  ) async
    -> Bool
  {
    do {
      try await model.move(note, to: folder)
      return true
    } catch {
      return false
    }
  }
}

/// A library on a full disk: everything can be read, nothing can be changed.
private struct ReadOnlyRepository: NoteRepository {
  let notes: [NoteSummary]

  func allNotes() async throws -> [NoteSummary] { notes }
  func note(id: UUID) async throws -> NoteSummary? { notes.first { $0.id == id } }
  func note(deliveryID: UUID) async throws -> NoteSummary? { nil }
  func allIDs() async throws -> Set<UUID> { Set(notes.map(\.id)) }
  func insert(_ note: NoteSummary, deliveryID: UUID?) async throws { throw full }
  func update(id: UUID, _ change: NoteChange) async throws { throw full }
  func delete(id: UUID) async throws { throw full }

  private var full: CocoaError { CocoaError(.fileWriteOutOfSpace) }
}
