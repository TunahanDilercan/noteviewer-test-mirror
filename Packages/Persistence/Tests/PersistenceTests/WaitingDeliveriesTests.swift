import Foundation
import Testing

@testable import Persistence

/// Deliveries that cannot be imported yet wait in the inbox and are reported (the
/// library shows Try Again), while sound deliveries are still imported. A missing inbox
/// and deliveries still being written are normal. No SwiftData.
@Suite("Waiting share deliveries")
struct WaitingDeliveriesTests {
  let temp = TemporaryDirectory()
  var files: NoteFileStore { NoteFileStore(root: temp.url.appending(path: "Notes")) }
  var inbox: InboxService { InboxService(root: temp.url.appending(path: "Inbox")) }

  private func ready(_ id: UUID) -> URL {
    inbox.root.appending(path: id.uuidString + InboxService.readySuffix)
  }

  private func page(_ title: String) -> Data {
    Data("<!DOCTYPE html><html><head><title>\(title)</title></head><body>x</body></html>".utf8)
  }

  private func processor(_ repository: any NoteRepository) -> InboxProcessor {
    InboxProcessor(inbox: inbox, importer: ImportService(repository: repository, files: files))
  }

  @Test("A damaged info.json waits and is reported; the sound one is imported; fixed, one note")
  func damagedInfoWaitsThenImportsOnce() async throws {
    let sound = try inbox.deliver(page("Sound"), kind: .file, filename: "a.html")
    let broken = try inbox.deliver(page("Broken"), kind: .file, filename: "b.html")
    let info = ready(broken).appending(path: InboxService.infoName)
    let goodInfo = try Data(contentsOf: info)
    try Data("{\"kind\": \"fi".utf8).write(to: info)
    let repository = InMemoryNoteRepository()

    let first = await processor(repository).process(fallbackEncodings: [])

    #expect(first.imported.map(\.id) == [sound])
    #expect(first.unreadable == 1 && first.hasWaitingDeliveries)
    #expect(FileManager.default.fileExists(atPath: ready(broken).path(percentEncoded: false)))

    try goodInfo.write(to: info)  // the delivery is readable again
    let retry = await processor(repository).process(fallbackEncodings: [])
    let again = await processor(repository).process(fallbackEncodings: [])

    #expect(retry.imported.map(\.id) == [broken])
    #expect(!retry.hasWaitingDeliveries, "nothing waits any more")
    #expect(again.imported.isEmpty && !again.hasWaitingDeliveries)
    #expect(await repository.allIDs() == [sound, broken], "one note each")
    #expect(try inbox.readyDeliveries().isEmpty)
  }

  @Test("An unreadable payload waits and is reported; restored, it imports once")
  func unreadablePayloadWaits() async throws {
    let sound = try inbox.deliver(page("Sound"), kind: .file, filename: "a.html")
    let broken = try inbox.deliver(page("Broken"), kind: .file, filename: "b.html")
    let payload = ready(broken).appending(path: InboxService.payloadName)
    let bytes = try Data(contentsOf: payload)
    try FileManager.default.removeItem(at: payload)
    try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: true)
    let repository = InMemoryNoteRepository()

    let first = await processor(repository).process(fallbackEncodings: [])
    #expect(first.imported.map(\.id) == [sound])
    #expect(first.retryLater == 1 && first.hasWaitingDeliveries)

    try FileManager.default.removeItem(at: payload)
    try bytes.write(to: payload)
    let retry = await processor(repository).process(fallbackEncodings: [])

    #expect(retry.imported.map(\.id) == [broken] && !retry.hasWaitingDeliveries)
    #expect(await repository.allIDs() == [sound, broken])
  }

  @Test("A storage failure waits and is reported; the retry makes one note")
  func storageFailureWaits() async throws {
    let id = try inbox.deliver(page("Later"), kind: .file, filename: "a.html")
    let repository = DeliveryResumeTests.FlakyLookup(failures: 1)

    let first = await processor(repository).process(fallbackEncodings: [])
    #expect(first.retryLater == 1 && first.hasWaitingDeliveries)

    let retry = await processor(repository).process(fallbackEncodings: [])
    #expect(retry.imported.map(\.id) == [id] && !retry.hasWaitingDeliveries)
    #expect(try await repository.allIDs() == [id])
  }

  @Test("No inbox folder yet, or a delivery still being written: nothing to report")
  func normalStatesAreQuiet() async throws {
    let repository = InMemoryNoteRepository()
    let none = await processor(repository).process(fallbackEncodings: [])
    #expect(!none.hasWaitingDeliveries)

    let partial = inbox.root.appending(path: UUID().uuidString + InboxService.partialSuffix)
    try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: true)
    let writing = await processor(repository).process(fallbackEncodings: [])
    #expect(!writing.hasWaitingDeliveries && writing == InboxResult())
  }

  @Test("An inbox folder that cannot be listed is reported, not taken as empty")
  func unlistableInboxIsReported() async throws {
    try FileManager.default.createDirectory(at: temp.url, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: inbox.root)  // a file where the folder should be

    let result = await processor(InMemoryNoteRepository()).process(fallbackEncodings: [])

    #expect(result.inboxUnreadable && result.hasWaitingDeliveries)
    #expect(throws: (any Error).self) { try inbox.scan() }
  }
}
