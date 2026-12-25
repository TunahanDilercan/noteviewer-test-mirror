import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

@MainActor
@Suite("Inbox and launch")
struct InboxAndLaunchTests {
  private func temporaryInbox() -> InboxService {
    InboxService(
      root: FileManager.default.temporaryDirectory
        .appending(path: "Inbox-\(UUID().uuidString)", directoryHint: .isDirectory))
  }

  @Test("A shared message without a page shows an error instead of disappearing")
  func rejectedShareIsShown() async throws {
    let inbox = temporaryInbox()
    try inbox.deliver(Data("See you at 5!".utf8), kind: .text, filename: nil)
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory(inbox: inbox), router: router)

    await model.refresh()

    #expect(router.presentedError != nil)
    #expect(model.notes.isEmpty)
    #expect(try inbox.readyDeliveries().isEmpty)
  }

  @Test("A shared page becomes a note on refresh")
  func sharedPageImports() async throws {
    let inbox = temporaryInbox()
    let html = "<!DOCTYPE html><html><head><title>Shared</title></head><body>x</body></html>"
    try inbox.deliver(Data(html.utf8), kind: .file, filename: "shared.html")
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory(inbox: inbox), router: router)

    await model.refresh()

    #expect(router.presentedError == nil)
    #expect(model.notes.map(\.title) == ["Shared"])
  }

  @Test("The library is shown while shared notes are still coming in")
  func libraryComesFirst() async throws {
    let inbox = temporaryInbox()
    let html = "<!DOCTYPE html><html><head><title>Shared</title></head><body>x</body></html>"
    try inbox.deliver(Data(html.utf8), kind: .file, filename: "shared.html")
    let here = NoteSummary(title: "Here", source: .paste, byteSize: 1)
    let dependencies = AppDependencies.inMemory([here], inbox: inbox)
    _ = await dependencies.reconcileOnce()
    let model = LibraryModel(dependencies: dependencies, router: AppRouter())
    // Importing needs the lock, so the shared note cannot arrive before it is given back.
    let (gate, open) = AsyncStream<Void>.makeStream()
    let (held, isHeld) = AsyncStream<Void>.makeStream()
    let holding = Task {
      await dependencies.storageLock.run {
        isHeld.finish()
        for await _ in gate {}
      }
    }
    for await _ in held {}

    let start = Task { await model.start() }
    for _ in 0..<500 where !model.hasLoaded { try await Task.sleep(for: .milliseconds(20)) }

    #expect(model.hasLoaded)
    #expect(model.notes.map(\.title) == ["Here"])
    open.finish()
    await holding.value
    await start.value
    #expect(Set(model.notes.map(\.title)) == ["Here", "Shared"])
  }

  @Test("The last note is the shared one that is still coming in, a known note opens at once")
  func lastNoteWaitsForShares() async throws {
    let inbox = temporaryInbox()
    let here = NoteSummary(
      title: "Here", source: .paste, byteSize: 1, createdAt: Date(timeIntervalSince1970: 0))
    let dependencies = AppDependencies.inMemory([here], inbox: inbox)
    let model = LibraryModel(dependencies: dependencies, router: AppRouter())
    await model.start()
    let html = "<!DOCTYPE html><html><head><title>Shared</title></head><body>x</body></html>"
    try inbox.deliver(Data(html.utf8), kind: .file, filename: "shared.html")

    let known = await model.find(.note(here.id))
    #expect(known.note?.title == "Here" && known.isCurrent && model.notes.count == 1)
    let last = await model.find(.last)
    #expect(last.note?.title == "Shared" && last.isCurrent)
  }

  @Test("Two windows starting together share one reconciliation run")
  func reconciliationRunsOnce() async throws {
    let dependencies = AppDependencies.inMemory()
    // The notes folder exists (as after any import): a missing folder keeps records.
    try FileManager.default.createDirectory(
      at: dependencies.files.root, withIntermediateDirectories: true)
    // A record without files: the first (and only) run must remove it.
    let dangling = NoteSummary(title: "Dangling", source: .paste, byteSize: 1)
    try await dependencies.repository.insert(dangling, deliveryID: nil)

    async let first = dependencies.reconcileOnce()
    async let second = dependencies.reconcileOnce()
    let reports = await [first, second]

    // A second run would have found nothing to remove and reported 0.
    #expect(reports.map { $0?.removedRecords } == [1, 1])

    // A later window gets the cached result; a new dangling record is not touched.
    let later = NoteSummary(title: "Later", source: .paste, byteSize: 1)
    try await dependencies.repository.insert(later, deliveryID: nil)
    _ = await dependencies.reconcileOnce()
    #expect(try await dependencies.repository.allIDs() == [later.id])
  }
}
