import Foundation
import Testing

@testable import Persistence

/// Shared text whose page declares an old encoding (or none) is stored as UTF-8. When
/// its render copy is rebuilt later, the letters must still be right, on every path. A
/// received file in a legacy encoding keeps its own rules. No SwiftData.
@Suite("Letters survive a rebuilt render copy")
struct TextEncodingTests {
  let temp = TemporaryDirectory()
  var files: NoteFileStore { NoteFileStore(root: temp.url.appending(path: "Notes")) }
  var inbox: InboxService { InboxService(root: temp.url.appending(path: "Inbox")) }

  static let ink = Data([0x70, 0x6B, 0x00, 0xFF, 0x42, 0x77])

  /// What rebuilds the copy.
  enum Path: String, CaseIterable, Sendable {
    /// The record is there; the same delivery is processed again.
    case saved
    /// Only the files are left; the delivery resumes them.
    case halfFinished
    /// Only the files are left; the launch repair restores the record.
    case launch
    /// The reader's Reload.
    case reload
  }

  private func page(_ declaration: String) -> String {
    "<!DOCTYPE html><html><head>\(declaration)<title>Café</title></head>"
      + "<body>Café ışğ</body></html>"
  }

  private func processor(_ repository: InMemoryNoteRepository) -> InboxProcessor {
    InboxProcessor(inbox: inbox, importer: ImportService(repository: repository, files: files))
  }

  private func render(_ id: UUID) throws -> String {
    try String(contentsOf: files.renderURL(for: id), encoding: .utf8)
  }

  @Test(
    "Shared text keeps its letters", arguments: ["<meta charset=\"windows-1252\">", ""],
    Path.allCases)
  func sharedTextKeepsLetters(declaration: String, path: Path) async throws {
    let first = InMemoryNoteRepository()
    let id = try inbox.deliver(
      Data("Here it is:\n\(page(declaration))".utf8), kind: .text, filename: nil)
    let ready = inbox.root.appending(path: id.uuidString + InboxService.readySuffix)
    let kept = temp.url.appending(path: "kept.ready")
    try FileManager.default.copyItem(at: ready, to: kept)

    #expect(await processor(first).process(fallbackEncodings: []).imported.map(\.id) == [id])
    let firstRender = try render(id)
    let original = try files.original(id: id)
    #expect(firstRender.contains("Café ışğ"))
    let ink = files.inkDirectory(for: id)
    try FileManager.default.createDirectory(at: ink, withIntermediateDirectories: true)
    try Self.ink.write(to: ink.appending(path: "page-1.drawing"))

    try FileManager.default.removeItem(at: files.renderURL(for: id))
    let repository = path == .halfFinished || path == .launch ? InMemoryNoteRepository() : first
    switch path {
    case .saved, .halfFinished:
      try FileManager.default.moveItem(at: kept, to: ready)
      let result = await processor(repository).process(fallbackEncodings: [])
      #expect(result.imported.map(\.id) == [id])
    case .launch:
      _ = try await Reconciler(repository: repository, files: files).run()
    case .reload:
      try files.regenerateRender(id: id, fallbackEncodings: [])
    }

    #expect(try render(id) == firstRender)
    #expect(try files.original(id: id) == original)
    #expect(try Data(contentsOf: ink.appending(path: "page-1.drawing")) == Self.ink)
    #expect(await repository.allIDs() == [id], "one note")
  }

  @Test("A received Windows-1252 file keeps its bytes and its letters")
  func legacyFileKeepsItsRules() async throws {
    let bytes = try #require(
      "<!DOCTYPE html><html><head><meta charset=\"windows-1252\"></head><body>Café</body></html>"
        .data(using: .windowsCP1252))
    let id = try inbox.deliver(bytes, kind: .file, filename: "cafe.html")
    let repository = InMemoryNoteRepository()
    _ = await processor(repository).process(fallbackEncodings: [])
    let firstRender = try render(id)

    try files.regenerateRender(id: id, fallbackEncodings: [])

    #expect(firstRender.contains("Café"))
    #expect(try render(id) == firstRender)
    #expect(try files.original(id: id) == bytes)
  }
}
