import Core
import Foundation
import Testing

@testable import Persistence

/// Backups and devices with something missing or damaged: what is whole comes back, what is
/// lost is told, and a file made by someone else brings nothing the app could not store.
@Suite("Backup repair")
struct BackupRepairTests {
  private let shelf = TemporaryDirectory()
  private var file: URL { shelf.url.appending(path: "backup.zip") }

  private func entry(_ id: UUID) -> BackupList.Note {
    .init(NoteSummary(id: id, title: "x", source: .paste, byteSize: 1), meta: nil)
  }

  private func makeArchive(_ notes: [BackupList.Note], _ files: [String: Data]) throws {
    let zip = try ZipWriter(url: file)
    for (name, data) in files { try zip.add(name, data) }
    try zip.add(
      BackupList.fileName, NoteFileStore.encoder.encode(BackupList(createdAt: .now, notes: notes)))
    try zip.finish()
  }

  @Test("Damaged handwriting is told when saving, and does not take the page with it")
  func damagedInk() async throws {
    let old = BackupDevice()
    let note = try await old.add(Samples.quiz)
    try await old.write("strokes", on: note.id)
    let folder = old.files.inkDirectory(for: note.id)
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path())
    let drawing = try #require(names.first { $0.hasSuffix(".drawing") })
    try Data().write(to: folder.appending(path: drawing))
    let made = try await old.backup.make(at: file)
    #expect(made == BackupResult(saved: 1, failed: 0, withoutInk: 1))

    let new = BackupDevice()
    let result = try await new.restore(file)
    #expect(result.added.map(\.id) == [note.id])
    #expect(result.withoutInk == 1)
    #expect(try new.files.original(id: note.id) == old.files.original(id: note.id))
    #expect(try new.files.ink(id: note.id).isEmpty)
  }

  @Test("A title, folder, zoom and place the app could not store are cut to what it can")
  func craftedValues() async throws {
    let id = UUID()
    var note = entry(id)
    note.title = String(repeating: "x", count: 100_000)
    note.folder = "a" + String(repeating: "\u{301}", count: 100_000)
    note.pageZoom = 1e300
    note.scrollPosition = -5
    try makeArchive([note], [BackupPath.original(id): Data(Samples.quiz.utf8)])
    let device = BackupDevice()
    #expect(try await device.restore(file).added.count == 1)
    let back = try #require(await device.repository.note(id: id))
    #expect(back.title.count == 120)
    #expect((back.folder?.unicodeScalars.count ?? 0) <= 1_200)
    #expect(back.pageZoom == 3)
    #expect(back.scrollPosition == 0)
  }

  @Test("A page larger than any note is not read")
  func hugePage() async throws {
    let id = UUID()
    let size = DocumentDecoder.defaultMaxBytes + 1
    try makeArchive([entry(id)], [BackupPath.original(id): Data(count: size)])
    let result = try await BackupDevice().restore(file)
    #expect(result.failed == 1)
    #expect(result.added.isEmpty)
  }

  @Test("Answers with a changed byte are told")
  func damagedAnswers() async throws {
    let old = BackupDevice()
    _ = try await old.add(Samples.quiz)
    _ = try await old.backup.make(at: file) { _ in Data("answers-of-the-quiz".utf8) }
    var bytes = try Data(contentsOf: file)
    let place = try #require(bytes.range(of: Data("answers-of-the-quiz".utf8)))
    bytes[place.lowerBound] ^= 1
    try bytes.write(to: file)
    let result = try await BackupDevice().restore(file)
    #expect(result.added.count == 1)
    #expect(result.withoutAnswers == 1)
  }

  @Test("A note whose page is gone gets it back and keeps its newer handwriting")
  func missingOriginal() async throws {
    let device = BackupDevice()
    let note = try await device.add(Samples.quiz)
    try await device.write("earlier", on: note.id)
    _ = try await device.backup.make(at: file)
    let page = try device.files.original(id: note.id)
    let ink = try device.files.ink(id: note.id)
    try FileManager.default.removeItem(at: device.files.originalURL(for: note.id))

    let result = try await device.restore(file)
    #expect(result.completed == [note.id])
    #expect(result.failed == 0)
    #expect(try device.files.original(id: note.id) == page)
    #expect(try device.files.ink(id: note.id) == ink)
    #expect(try await device.restore(file).kept == 1)
  }

  @Test("Files the library lost become the note again, with their newer handwriting")
  func folderWithoutNote() async throws {
    let device = BackupDevice()
    let note = try await device.add(Samples.quiz)
    _ = try await device.backup.make(at: file)
    try await device.write("newer", on: note.id)
    let ink = try device.files.ink(id: note.id)
    try await device.repository.delete(id: note.id)
    try Data("{".utf8).write(to: device.files.metaURL(for: note.id))

    let result = try await device.restore(file)
    #expect(result.added.map(\.id) == [note.id])
    #expect(try device.files.ink(id: note.id) == ink)
    #expect(try device.files.meta(id: note.id).id == note.id)
    #expect(await device.repository.note(id: note.id)?.title == note.title)
  }

  @Test("Files of something else in its place stay, and the note comes back beside them")
  func foreignFolder() async throws {
    let device = BackupDevice()
    let note = try await device.add(Samples.quiz)
    try await device.write("strokes", on: note.id)
    _ = try await device.backup.make(at: file)
    try await device.repository.delete(id: note.id)
    try Data("other page".utf8).write(to: device.files.originalURL(for: note.id))
    try FileManager.default.removeItem(at: device.files.metaURL(for: note.id))

    let added = try #require(try await device.restore(file).added.first)
    #expect(added.id != note.id)
    #expect(try device.files.original(id: note.id) == Data("other page".utf8))
    #expect(try await device.ink(added.id).workingCopy()?.noteID == added.id)
    #expect(try await device.restore(file).kept == 1)
  }

  @Test("Handwriting that comes back into a copy is reported for the copy")
  func inkIntoCopy() async throws {
    let sample = UUID()
    let old = BackupDevice()
    _ = try await old.add(Samples.quiz, deliveryID: sample)
    try await old.write("strokes", on: sample)
    _ = try await old.backup.make(at: file)
    let new = BackupDevice()
    _ = try await new.add(Samples.cdn, deliveryID: sample)
    let copy = try #require(try await new.restore(file).added.first)
    try FileManager.default.removeItem(at: new.files.inkDirectory(for: copy.id))
    #expect(try await new.restore(file).completed == [copy.id])
  }

  @Test("A note that was here gets its answers only when it has none", arguments: [true, false])
  func answersOfNoteThatWasHere(hasSome: Bool) async throws {
    let sample = UUID()
    let old = BackupDevice()
    _ = try await old.add(Samples.quiz, deliveryID: sample)
    try await old.write("strokes", on: sample)
    _ = try await old.backup.make(at: file) { _ in Data("answers".utf8) }
    let new = BackupDevice()
    _ = try await new.add(Samples.quiz, deliveryID: sample)
    let written = Written()
    let result = try await new.backup.restore(
      from: file, fallbackEncodings: [], hasAnswers: { _ in hasSome },
      answers: { id, _ in await written.add(id) })
    #expect(result.completed == [sample])
    #expect(await written.ids == (hasSome ? [] : [sample]))
    #expect(result.withoutAnswers == (hasSome ? 1 : 0))
  }

  private actor Written {
    private(set) var ids: [UUID] = []
    func add(_ id: UUID) { ids.append(id) }
  }
}
