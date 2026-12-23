import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

/// The library shows waiting shared notes with Try Again (through `refresh()`), keeps
/// importing sound ones, starts one attempt per double tap and clears the state once
/// nothing waits.
@MainActor
@Suite("Waiting shares in the library")
struct WaitingSharesTests {
  private func page(_ title: String) -> Data {
    Data("<!DOCTYPE html><html><head><title>\(title)</title></head><body>x</body></html>".utf8)
  }

  @Test("A sound and a damaged share: one imports, one waits; fixed, Try Again adds it once")
  func soundAndDamagedTogether() async throws {
    let inbox = InboxService(
      root: FileManager.default.temporaryDirectory
        .appending(path: "Inbox-\(UUID().uuidString)", directoryHint: .isDirectory))
    try inbox.deliver(page("Sound"), kind: .file, filename: "a.html")
    let broken = try inbox.deliver(page("Damaged"), kind: .file, filename: "b.html")
    let info = inbox.root.appending(path: broken.uuidString + ".ready")
      .appending(path: "info.json")
    let goodInfo = try Data(contentsOf: info)
    try Data("{".utf8).write(to: info)
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory(inbox: inbox), router: router)

    await model.refresh()

    #expect(model.notes.map(\.title) == ["Sound"], "the sound share is imported")
    #expect(model.hasWaitingShares, "the damaged one is shown as waiting")
    #expect(router.presentedError == nil, "no alert to dismiss; the notice is enough")

    try goodInfo.write(to: info)
    async let first: Void = model.retryWaitingShares()
    async let second: Void = model.retryWaitingShares()  // a double tap
    _ = await (first, second)

    #expect(!model.hasWaitingShares && !model.isRetryingShares, "cleared after success")
    #expect(model.notes.map(\.title).sorted() == ["Damaged", "Sound"], "one note each")
    #expect(try inbox.readyDeliveries().isEmpty)
  }

  @Test("No inbox folder yet: nothing is waiting")
  func noInboxIsQuiet() async {
    let inbox = InboxService(
      root: FileManager.default.temporaryDirectory
        .appending(path: "Inbox-\(UUID().uuidString)", directoryHint: .isDirectory))
    let model = LibraryModel(dependencies: .inMemory(inbox: inbox), router: AppRouter())

    await model.refresh()

    #expect(!model.hasWaitingShares)
  }
}
