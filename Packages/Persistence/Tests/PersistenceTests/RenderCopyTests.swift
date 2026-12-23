import Foundation
import Testing

@testable import Persistence

/// One render-copy check for launch repair, a half-finished delivery and a saved
/// delivery: an absent or empty copy is rebuilt from the verified original; a directory,
/// a link or an unreadable copy is left alone and the delivery waits. Also: the bundled
/// sample note opens again after the app's language changed. No SwiftData.
@Suite("Render copy and sample note")
struct RenderCopyTests {
  let temp = TemporaryDirectory()
  var files: NoteFileStore { NoteFileStore(root: temp.url.appending(path: "Notes")) }
  var inbox: InboxService { InboxService(root: temp.url.appending(path: "Inbox")) }

  static let page = Data(Samples.quiz.utf8)
  static let ink = Data([0x70, 0x6B, 0x00, 0xFF, 0x42, 0x77])

  /// Which way the delivery reaches its note.
  enum Path: String, CaseIterable, Sendable {
    /// Files on disk, no record: the import resumes them.
    case halfFinished
    /// The app's launch order: `Reconciler`, then `InboxProcessor`.
    case launch
    /// The record exists already (an earlier attempt inserted it).
    case saved
  }

  /// What is at `render.html`.
  enum Render: String, CaseIterable, Sendable {
    case empty, directory, link
  }

  /// Delivers the page and leaves its note directory: matching original, valid
  /// metadata, ink and the given render path.
  private func delivered(
    render: Render, path: Path, repository: InMemoryNoteRepository
  )
    async throws -> UUID
  {
    let id = try inbox.deliver(Self.page, kind: .file, filename: "ders.html")
    let summary = NoteSummary(id: id, title: "Mitoz", source: .shareExtension, byteSize: 1)
    try files.create(
      id: id, original: Self.page, render: "unused", meta: NoteMeta(summary, deliveryID: id))
    try FileManager.default.removeItem(at: files.renderURL(for: id))
    let ink = files.inkDirectory(for: id)
    try FileManager.default.createDirectory(at: ink, withIntermediateDirectories: true)
    try Self.ink.write(to: ink.appending(path: "page-1.drawing"))
    switch render {
    case .empty:
      try Data().write(to: files.renderURL(for: id))
    case .directory:
      try FileManager.default.createDirectory(
        at: files.renderURL(for: id), withIntermediateDirectories: true)
    case .link:
      let target = temp.url.appending(path: "elsewhere.html")
      try Data("not this note".utf8).write(to: target)
      try FileManager.default.createSymbolicLink(
        at: files.renderURL(for: id), withDestinationURL: target)
    }
    if path == .saved { await repository.insert(summary, deliveryID: id) }
    return id
  }

  private func process(_ path: Path, _ repository: InMemoryNoteRepository) async -> InboxResult {
    if path == .launch { _ = try? await Reconciler(repository: repository, files: files).run() }
    return await InboxProcessor(
      inbox: inbox, importer: ImportService(repository: repository, files: files)
    ).process(fallbackEncodings: [])
  }

  private func isReady(_ id: UUID) -> Bool {
    FileManager.default.fileExists(
      atPath: inbox.root.appending(path: id.uuidString + InboxService.readySuffix)
        .path(percentEncoded: false))
  }

  private func renderType(_ id: UUID) -> FileAttributeType? {
    let path = files.renderURL(for: id).path(percentEncoded: false)
    return (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
  }

  private func renderText(_ id: UUID) -> String? {
    try? String(contentsOf: files.renderURL(for: id), encoding: .utf8)
  }

  private func originalAndInkAreUntouched(_ id: UUID) throws {
    #expect(try files.original(id: id) == Self.page)
    let page = files.inkDirectory(for: id).appending(path: "page-1.drawing")
    #expect(try Data(contentsOf: page) == Self.ink)
  }

  @Test(
    "A render path that is a directory or a link: left alone, the delivery waits",
    arguments: [Render.directory, .link], Path.allCases)
  func blockedRenderWaits(render: Render, path: Path) async throws {
    let repository = InMemoryNoteRepository()
    let id = try await delivered(render: render, path: path, repository: repository)
    let typeBefore = renderType(id)

    for _ in 1...2 {
      let result = await process(path, repository)
      #expect(result.retryLater == 1 && result.imported.isEmpty, "\(path)")
    }

    #expect(isReady(id), "the attachment stays in .ready")
    #expect(renderType(id) == typeBefore, "the path is not replaced")
    if render == .link {
      let target = temp.url.appending(path: "elsewhere.html")
      #expect(try Data(contentsOf: target) == Data("not this note".utf8), "nothing written through")
    }
    #expect(await repository.allIDs() == (path == .saved ? [id] : []), "no new record")
    try originalAndInkAreUntouched(id)
  }

  @Test(
    "An empty render copy is rebuilt from the original; then .ready goes", arguments: Path.allCases)
  func emptyRenderIsRebuilt(path: Path) async throws {
    let repository = InMemoryNoteRepository()
    let id = try await delivered(render: .empty, path: path, repository: repository)

    let result = await process(path, repository)

    #expect(result.imported.map(\.id) == [id])
    #expect(renderText(id)?.contains("Content-Security-Policy") == true, "readable and sandboxed")
    #expect(renderType(id) == .typeRegular)
    #expect(!isReady(id))
    #expect(await repository.allIDs() == [id], "one note")
    try originalAndInkAreUntouched(id)
  }

  // MARK: - Sample note

  static let sampleID = UUID()
  static let englishSample = Data(
    "<!DOCTYPE html><html lang=\"en\"><head><title>Sample</title></head><body>Hi</body></html>"
      .utf8)
  static let turkishSample = Data(
    "<!DOCTYPE html><html lang=\"tr\"><head><title>Örnek</title></head><body>Selam</body></html>"
      .utf8)

  private func sample(_ bytes: Data) -> ImportRequest {
    ImportRequest(payload: .file(bytes, filename: nil), source: .sample, deliveryID: Self.sampleID)
  }

  @Test(
    "Sample note in another language opens the existing note; original and ink kept",
    arguments: [false, true])
  func sampleOpensAfterLanguageChange(recordLost: Bool) async throws {
    let first = InMemoryNoteRepository()
    let note = try await ImportService(repository: first, files: files)
      .importNote(sample(Self.englishSample))
    let ink = files.inkDirectory(for: note.id)
    try FileManager.default.createDirectory(at: ink, withIntermediateDirectories: true)
    try Self.ink.write(to: ink.appending(path: "page-1.drawing"))
    // Record lost: only the files are left (the import resumes them).
    let repository = recordLost ? InMemoryNoteRepository() : first

    let again = try await ImportService(repository: repository, files: files)
      .importNote(sample(Self.turkishSample))

    #expect(again.id == note.id, "the existing sample opens")
    #expect(await repository.allIDs() == [note.id], "one sample")
    #expect(try files.original(id: note.id) == Self.englishSample, "its original is kept")
    #expect(try Data(contentsOf: ink.appending(path: "page-1.drawing")) == Self.ink)
  }
}
