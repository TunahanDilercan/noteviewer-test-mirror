import Core
import CoreTransferable
import Foundation
import Persistence
import Testing
import UniformTypeIdentifiers

@testable import HTMLAIViewer

/// The share sheet: what other apps hand over, what is saved for the app and what is said
/// when it cannot be. The extension's own files are compiled into this test bundle, because
/// an extension cannot be loaded into a test.
@MainActor
@Suite("Share sheet")
struct ShareIntakeTests {
  private let inbox = InboxService(
    root: FileManager.default.temporaryDirectory
      .appending(path: "Inbox-\(UUID().uuidString)", directoryHint: .isDirectory))

  // MARK: - One file

  @Test("A shared HTML file arrives in the library byte for byte, under its own title")
  func fileArrivesUnchanged() async throws {
    let original = page("Photosynthesis")
    let share = ShareModel(inbox: inbox)

    await share.start(with: [item(file(original, name: "Lesson 4"))])

    #expect(share.state == .saved(except: nil))
    let delivery = try #require(try inbox.readyDeliveries().first)
    #expect(delivery.info.kind == .file)
    #expect(delivery.info.filename == "Lesson 4.html", "a name without an ending gets one")
    #expect(try delivery.payload() == original)

    let router = AppRouter()
    let dependencies = AppDependencies.inMemory(inbox: inbox)
    let library = LibraryModel(dependencies: dependencies, router: router)
    await library.refresh()
    let note = try #require(library.notes.first)
    #expect(note.title == "Photosynthesis")
    #expect(try Data(contentsOf: dependencies.files.originalURL(for: note.id)) == original)
    #expect(try inbox.readyDeliveries().isEmpty, "nothing is left to import twice")
  }

  @Test("A name that ends in .htm or .HTML is kept", arguments: ["notes.htm", "NOTES.HTML"])
  func fileNameIsKept(name: String) async throws {
    await ShareModel(inbox: inbox).start(with: [item(file(page("A"), name: name))])
    #expect(try inbox.readyDeliveries().map(\.info.filename) == [name])
  }

  @Test("A message sent along with the file is not taken for a second note")
  func captionIsIgnored() async throws {
    let share = ShareModel(inbox: inbox)
    await share.start(with: [item(text("Look at this!"), file(page("Cells"), name: "cells.html"))])
    #expect(share.state == .saved(except: nil))
    #expect(try inbox.readyDeliveries().count == 1)
  }

  @Test("The app's own Share button hands over a file the extension can read")
  func ownShareButton() async throws {
    let original = page("From a friend")
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).html")
    try original.write(to: url)
    let provider = NSItemProvider()
    provider.register(NoteFile(url: url, filename: "Cells.html"))
    let share = ShareModel(inbox: inbox)

    await share.start(with: [item(provider)])

    #expect(share.state == .saved(except: nil))
    let delivery = try #require(try inbox.readyDeliveries().first)
    #expect(try delivery.payload() == original)
    #expect(delivery.info.filename == "Cells.html")
  }

  @Test("An app that hands over only the address of its file, or only a string")
  func otherWaysToShare() async throws {
    let original = page("Address")
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).html")
    try original.write(to: url)
    let address = NSItemProvider(item: url as NSURL, typeIdentifier: UTType.html.identifier)
    let string = String(decoding: page("String"), as: UTF8.self)
    let words = NSItemProvider(
      item: string as NSString, typeIdentifier: UTType.plainText.identifier)

    for provider in [address, words] {
      let share = ShareModel(inbox: inbox)
      await share.start(with: [item(provider)])
      #expect(share.state == .saved(except: nil))
    }
    let saved = try inbox.readyDeliveries().map { try $0.payload() }
    #expect(Set(saved) == [original, Data(string.utf8)])
  }

  @Test("Only the address of a file: a page is saved under the file's name, a photo refused")
  func fileAddress() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let original = page("Cells")
    let note = folder.appending(path: "Cells.html")
    try original.write(to: note)
    let photo = folder.appending(path: "photo.png")
    try Data([1, 2, 3]).write(to: photo)
    func address(_ url: URL) -> NSItemProvider {
      NSItemProvider(item: url as NSURL, typeIdentifier: UTType.fileURL.identifier)
    }

    let share = ShareModel(inbox: inbox)
    await share.start(with: [item(address(note))])
    #expect(share.state == .saved(except: nil))
    let delivery = try #require(try inbox.readyDeliveries().first)
    #expect(try delivery.payload() == original)
    #expect(delivery.info.filename == "Cells.html")

    await share.start(with: [item(address(photo))])
    #expect(!share.canRetry, "a photo never becomes a note")
    await share.start(with: [item(address(folder.appending(path: "gone.html")))])
    #expect(share.canRetry, "a file that is not there yet can still come")
  }

  // MARK: - Several files

  @Test("Every shared file is saved, not only the first", arguments: [true, false])
  func severalFiles(inOneItem: Bool) async throws {
    let files = ["one", "two", "three"].map { file(page($0), name: $0 + ".html") }
    let share = ShareModel(inbox: inbox)

    await share.start(with: inOneItem ? [item(files)] : files.map { item($0) })

    #expect(share.state == .saved(except: nil))
    let names = try inbox.readyDeliveries().compactMap(\.info.filename)
    #expect(Set(names) == ["one.html", "two.html", "three.html"])
  }

  @Test("One bad file among good ones: the good ones are saved and the bad one is named")
  func oneOfSeveralIsRefused() async throws {
    let empty = file(Data(), name: "empty.html")
    let share = ShareModel(inbox: inbox)

    await share.start(with: [item(empty, file(page("Good"), name: "good.html"))])

    #expect(share.state == .saved(except: .rejected(.emptyInput)))
    #expect(!share.canRetry, "an empty file stays empty")
    #expect(try inbox.readyDeliveries().map(\.info.filename) == ["good.html"])
  }

  // MARK: - Text

  @Test("A page copied as text is saved as text")
  func textPage() async throws {
    let share = ShareModel(inbox: inbox)
    await share.start(with: [item(text(String(decoding: page("Copied"), as: UTF8.self)))])
    #expect(share.state == .saved(except: nil))
    #expect(try inbox.readyDeliveries().map(\.info.kind) == [.text])
  }

  @Test("A selection shared as rich text: its plain text is the page, not the HTML piece")
  func richTextFallsBackToPlainText() async throws {
    let source = page("From a chat")
    let provider = NSItemProvider()
    register(Data("<p>&lt;!DOCTYPE html&gt;</p>".utf8), as: .html, in: provider)
    register(source, as: .plainText, in: provider)
    let share = ShareModel(inbox: inbox)

    await share.start(with: [item(provider)])

    #expect(share.state == .saved(except: nil))
    let delivery = try #require(try inbox.readyDeliveries().first)
    #expect(delivery.info.kind == .text)
    #expect(try delivery.payload() == source)
  }

  // MARK: - Refused

  @Test("An ordinary message is refused here, not lost later in the app")
  func plainMessageIsRefused() async throws {
    let share = ShareModel(inbox: inbox)
    await share.start(with: [item(text("See you at eight"))])
    #expect(share.state == .failed(.rejected(.notHTMLDocument(kind: .plainText))))
    #expect(!share.canRetry)
    #expect(try inbox.readyDeliveries().isEmpty)
  }

  @Test("A picture has nothing for the app")
  func pictureIsRefused() async {
    let provider = NSItemProvider()
    register(Data([1, 2, 3]), as: .png, in: provider)
    let share = ShareModel(inbox: inbox)
    await share.start(with: [item(provider)])
    #expect(share.state == .failed(.nothingSupported))
    await share.start(with: [])
    #expect(share.state == .failed(.nothingSupported))
  }

  @Test("A file over the size limit is refused before it is copied")
  func tooLarge() async throws {
    let big = page("Big") + Data(repeating: 0x20, count: ShareIntake.maxBytes)
    let share = ShareModel(inbox: inbox)
    await share.start(with: [item(file(big, name: "big.html"))])
    #expect(share.state == .failed(.tooLarge))
    #expect(!share.canRetry)
    #expect(try inbox.readyDeliveries().isEmpty)
  }

  // MARK: - Try Again

  @Test("A file still downloading: Try Again saves it once it is there, and only once")
  func lateFile() async throws {
    let late = LateFile(page("Late"))
    let share = ShareModel(inbox: inbox)

    await share.start(with: [item(file(page("Ready"), name: "ready.html"), late.provider)])
    #expect(share.state == .saved(except: .readFailed))
    #expect(share.canRetry)

    late.arrive()
    async let first: Void = share.retry()
    async let second: Void = share.retry()  // a double tap
    _ = await (first, second)

    #expect(share.state == .saved(except: nil))
    #expect(!share.canRetry)
    #expect(try inbox.readyDeliveries().count == 2, "the first file is not sent again")
  }

  @Test("No shared storage: said as such, and Try Again stays")
  func noInbox() async {
    let share = ShareModel(inbox: nil)
    await share.start(with: [item(file(page("A"), name: "a.html"))])
    #expect(share.state == .failed(.inboxUnavailable))
    #expect(share.canRetry)
  }

  @Test("Nothing can be written: no success is shown; with space again, Try Again saves it")
  func writeFails() async throws {
    // A file where the inbox folder should be.
    try Data().write(to: inbox.root)
    let share = ShareModel(inbox: inbox)
    await share.start(with: [item(file(page("A"), name: "a.html"))])
    #expect(share.state == .failed(.writeFailed))

    try FileManager.default.removeItem(at: inbox.root)
    await share.retry()
    #expect(share.state == .saved(except: nil))
    #expect(try inbox.readyDeliveries().count == 1)
  }

  @Test("Closed before anything was written: nothing is saved later")
  func cancelled() async throws {
    let share = ShareModel(inbox: inbox)
    share.cancel()
    await share.start(with: [item(file(page("A"), name: "a.html"))])
    #expect(try inbox.readyDeliveries().isEmpty)
  }

  // MARK: - Helpers

  private func page(_ title: String) -> Data {
    Data(
      "<!DOCTYPE html><html><head><title>\(title)</title></head><body><p>ğ é 水</p></body></html>"
        .utf8)
  }

  private func item(_ providers: NSItemProvider...) -> NSExtensionItem { item(providers) }

  private func item(_ providers: [NSItemProvider]) -> NSExtensionItem {
    let item = NSExtensionItem()
    item.attachments = providers
    return item
  }

  private func file(_ data: Data, name: String) -> NSItemProvider {
    let provider = NSItemProvider()
    provider.suggestedName = name
    register(data, as: .html, in: provider)
    return provider
  }

  private func text(_ text: String) -> NSItemProvider {
    let provider = NSItemProvider()
    register(Data(text.utf8), as: .plainText, in: provider)
    return provider
  }

  private func register(_ data: Data, as type: UTType, in provider: NSItemProvider) {
    provider.registerDataRepresentation(for: type, visibility: .all) { done in
      done(data, nil)
      return nil
    }
  }
}

/// A provider whose file cannot be read until it has arrived.
@MainActor
private final class LateFile {
  private let flag: URL
  let provider = NSItemProvider()

  init(_ data: Data) {
    let flag = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    self.flag = flag
    provider.suggestedName = "late.html"
    provider.registerDataRepresentation(for: .html, visibility: .all) { done in
      let isHere = FileManager.default.fileExists(atPath: flag.path(percentEncoded: false))
      done(isHere ? data : nil, isHere ? nil : CocoaError(.fileReadUnknown))
      return nil
    }
  }

  func arrive() { try? Data().write(to: flag) }
}
