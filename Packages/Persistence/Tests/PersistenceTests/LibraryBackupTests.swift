import Core
import Foundation
import Testing

@testable import Persistence

/// Back up, lose everything, restore: the same notes and the same handwriting. A second
/// restore changes nothing, and nothing on the device is ever replaced.
@Suite("Library backup")
struct LibraryBackupTests {
  /// A device with its own notes.
  private struct Device {
    let folder = TemporaryDirectory()
    let repository = InMemoryNoteRepository()
    let files: NoteFileStore
    let importer: ImportService
    let backup: LibraryBackup

    init() {
      files = NoteFileStore(root: folder.url.appending(path: "Notes"))
      let lock = StorageLock()
      importer = ImportService(repository: repository, files: files, lock: lock)
      backup = LibraryBackup(repository: repository, files: files, lock: lock)
    }

    func add(_ html: String, deliveryID: UUID? = nil) async throws -> NoteSummary {
      try await importer.importNote(
        ImportRequest(payload: .text(html), source: .paste, deliveryID: deliveryID))
    }

    func ink(_ id: UUID) -> InkStore {
      InkStore(
        directory: files.inkDirectory(for: id), isBlank: { _ in false }, isReadable: { _ in true },
        noteExists: { true })
    }

    func openToWrite(_ id: UUID) async throws -> InkWorkingCopy {
      try await ink(id).openOrCreateWorkingCopy(
        noteID: id, document: Data("PDF".utf8), pageCount: 2,
        pageSize: InkSize(width: 595, height: 842))
    }

    /// Writes on the first page the way the reader does.
    func write(_ drawing: String, on id: UUID) async throws {
      let page = try await openToWrite(id).pageID(0)
      _ = try await ink(id).save(Data(drawing.utf8), for: page, baseRevision: 0)
      try await ink(id).keepRecovered(Data("older".utf8), for: page)
    }

    func restore(_ url: URL) async throws -> RestoreResult {
      try await backup.restore(from: url, fallbackEncodings: [.windowsCP1252])
    }
  }

  private let shelf = TemporaryDirectory()
  private var file: URL { shelf.url.appending(path: "backup.zip") }

  @Test("Everything comes back on an empty device, and a second restore adds nothing")
  func roundTrip() async throws {
    let old = Device()
    let written = try await old.add(Samples.quiz)
    let plain = try await old.add(Samples.cdn)
    try await old.write("strokes", on: written.id)
    try await old.repository.update(id: written.id, .title("Mitoz 2"))
    try await old.repository.update(id: written.id, .folder("Biyoloji"))
    try await old.repository.update(id: written.id, .favorite(true))
    try await old.repository.update(
      id: plain.id, .readingState(scrollPosition: 420, pageZoom: 1.5))
    let made = try await old.backup.make(at: file) { id in
      id == written.id ? Data("answers".utf8) : nil
    }
    #expect(made == BackupResult(saved: 2, failed: 0))

    let new = Device()
    let given = Received()
    let result = try await new.backup.restore(
      from: file, fallbackEncodings: [.windowsCP1252],
      answers: { id, data in await given.keep(data, for: id) })
    #expect(Set(result.added.map(\.id)) == [written.id, plain.id])
    #expect(result.failed == 0)
    #expect(await given.answers == [written.id: Data("answers".utf8)])

    let back = try #require(await new.repository.note(id: written.id))
    #expect(back.title == "Mitoz 2")
    #expect(back.folder == "Biyoloji")
    #expect(back.isFavorite)
    #expect(await new.repository.note(id: plain.id)?.scrollPosition == 420)
    for id in [written.id, plain.id] {
      #expect(try new.files.original(id: id) == old.files.original(id: id))
      #expect(try new.files.ink(id: id) == old.files.ink(id: id))
    }
    #expect(try new.files.ink(id: written.id).count == 4, "manifest, pages, drawing, recovered")

    let again = try await new.restore(file)
    #expect(again.added.isEmpty)
    #expect(again.kept == 2)
    #expect(await new.repository.allNotes().count == 2)
  }

  @Test("A note on the device keeps its own state")
  func keepsWhatIsHere() async throws {
    let device = Device()
    let note = try await device.add(Samples.quiz)
    try await device.write("earlier", on: note.id)
    _ = try await device.backup.make(at: file)

    try await device.repository.update(id: note.id, .title("Newer name"))
    let ink = try device.files.ink(id: note.id)
    let result = try await device.restore(file)
    #expect(result.kept == 1)
    #expect(await device.repository.note(id: note.id)?.title == "Newer name")
    #expect(try device.files.ink(id: note.id) == ink)
  }

  @Test("The sample note opened on a new device gets its handwriting back")
  func sampleGetsInk() async throws {
    let sample = UUID()
    let old = Device()
    _ = try await old.add(Samples.quiz, deliveryID: sample)
    try await old.write("strokes", on: sample)
    _ = try await old.backup.make(at: file)

    let new = Device()
    _ = try await new.add(Samples.quiz, deliveryID: sample)
    #expect(try await new.restore(file).gotHandwriting == [sample])
    #expect(try new.files.ink(id: sample) == old.files.ink(id: sample))
  }

  @Test("A page to write on that is still blank makes way for the handwriting")
  func blankPageMakesWay() async throws {
    let sample = UUID()
    let old = Device()
    _ = try await old.add(Samples.quiz, deliveryID: sample)
    try await old.write("strokes", on: sample)
    _ = try await old.backup.make(at: file)

    let new = Device()
    _ = try await new.add(Samples.quiz, deliveryID: sample)
    _ = try await new.openToWrite(sample)
    #expect(try await new.restore(file).gotHandwriting == [sample])
    #expect(try new.files.ink(id: sample) == old.files.ink(id: sample))
  }

  /// The sample note has one id, but another page in each language.
  @Test("Handwriting on another version of a note comes back as a note of its own, once")
  func otherVersion() async throws {
    let sample = UUID()
    let old = Device()
    _ = try await old.add(Samples.quiz, deliveryID: sample)
    try await old.write("strokes", on: sample)
    _ = try await old.backup.make(at: file) { _ in Data("answers".utf8) }

    let new = Device()
    _ = try await new.add(Samples.cdn, deliveryID: sample)
    let result = try await new.restore(file)
    let added = try #require(result.added.first)
    #expect(added.id != sample)
    #expect(result.withoutAnswers == 1)
    #expect(try new.files.original(id: added.id) == old.files.original(id: sample))
    // The page's list names its note; the app opens the writing only when that is right.
    let ink = new.ink(added.id)
    let copy = try #require(try await ink.workingCopy())
    #expect(copy.noteID == added.id)
    #expect(try await ink.drawings(of: copy)[0]?.drawing == Data("strokes".utf8))
    #expect(try new.files.original(id: sample) != old.files.original(id: sample))

    let again = try await new.restore(file)
    #expect(again.added.isEmpty)
    #expect(again.kept == 1)
  }

  @Test("A page keeps its letters on a device in another language")
  func encodingTravels() async throws {
    let page = "<!DOCTYPE html><html><head><title>ışık</title></head><body>ğüş</body></html>"
    let bytes = try #require(page.data(using: .windowsCP1254))
    let old = Device()
    let note = try await old.importer.importNote(
      ImportRequest(
        payload: .file(bytes, filename: "a.html"), source: .openIn,
        fallbackEncodings: [.windowsCP1254]))
    _ = try await old.backup.make(at: file)
    let new = Device()
    #expect(try await new.restore(file).added.count == 1)
    func render() throws -> String {
      try String(contentsOf: new.files.renderURL(for: note.id), encoding: .utf8)
    }
    #expect(try render().contains("ğüş"))
    // Also when the copy is made again, e.g. by a newer version of the app.
    try new.files.regenerateRender(id: note.id, fallbackEncodings: [.windowsCP1252])
    #expect(try render().contains("ğüş"))
  }

  @Test("Answers that cannot be saved or brought back are told")
  func lostAnswers() async throws {
    let old = Device()
    _ = try await old.add(Samples.quiz)
    let broken = try await old.backup.make(at: file) { _ in throw CocoaError(.fileReadUnknown) }
    #expect(broken == BackupResult(saved: 1, failed: 0, withoutAnswers: 1))
    _ = try await old.backup.make(at: file) { _ in Data("answers".utf8) }
    let result = try await Device().backup.restore(
      from: file, fallbackEncodings: [], answers: { _, _ in throw CocoaError(.fileWriteUnknown) })
    #expect(result.added.count == 1)
    #expect(result.withoutAnswers == 1)
  }

  @Test("Handwriting whose list names a file outside the note is refused")
  func craftedInk() async throws {
    let id = UUID()
    let copy = UUID()
    let manifest = """
      {"format":1,"pages":{"0":{"file":"../../x/original.html","revision":1}},
      "workingCopy":{"createdAt":0,"id":"\(copy)","noteID":"\(id)","pageCount":1,
      "pageSize":{"height":842,"width":595}}}
      """
    try makeArchive(
      BackupList(
        createdAt: .now,
        notes: [.init(NoteSummary(id: id, title: "x", source: .paste, byteSize: 1), meta: nil)]),
      files: [
        BackupPath.original(id): Samples.quiz, BackupPath.ink(id, "manifest.json"): manifest,
        BackupPath.ink(id, "\(copy.uuidString).pdf"): "PDF",
      ])
    let device = Device()
    let result = try await device.restore(file)
    #expect(result.added.isEmpty)
    #expect(result.failed == 1)
    #expect(try device.files.storedIDs().isEmpty)
  }

  @Test("A note that cannot be read is told, the others are saved")
  func unreadableNote() async throws {
    let device = Device()
    let lost = try await device.add(Samples.quiz)
    _ = try await device.add(Samples.cdn)
    try FileManager.default.removeItem(at: device.files.originalURL(for: lost.id))
    #expect(try await device.backup.make(at: file) == BackupResult(saved: 1, failed: 1))
    #expect(try await Device().restore(file).added.count == 1)
  }

  @Test("Other files are refused as a whole")
  func notABackup() async throws {
    try Data(Samples.quiz.utf8).write(to: file)
    await #expect(throws: BackupError.unreadable) { try await Device().restore(file) }

    let zip = try ZipWriter(url: file)
    try zip.add("photo.jpg", Data([1]))
    try zip.finish()
    await #expect(throws: BackupError.unreadable) { try await Device().restore(file) }

    try makeArchive(BackupList(format: 2, createdAt: .now, notes: []), files: [:])
    await #expect(throws: BackupError.unreadable) { try await Device().restore(file) }
  }

  @Test("A crafted archive writes nothing outside the note, and no page that is none")
  func craftedArchive() async throws {
    let id = UUID()
    let other = UUID()
    func entry(_ id: UUID) -> BackupList.Note {
      BackupList.Note(
        NoteSummary(id: id, title: "x", source: .paste, byteSize: 1), meta: nil)
    }
    try makeArchive(
      BackupList(createdAt: .now, notes: [entry(id), entry(other)]),
      files: [
        BackupPath.original(id): Samples.quiz,
        BackupPath.ink(id, "../../escaped.json"): "x",
        BackupPath.ink(id, "/etc/x.json"): "x",
        BackupPath.ink(id, "recovered/../../y.pdf"): "x",
        BackupPath.original(other): "only words",
      ])
    let device = Device()
    let result = try await device.restore(file)
    #expect(result.added.map(\.id) == [id])
    #expect(result.failed == 1)
    let written = try FileManager.default.subpathsOfDirectory(atPath: device.folder.url.path())
    #expect(!written.contains { $0.hasSuffix("escaped.json") || $0.hasSuffix("y.pdf") })
  }

  private func makeArchive(_ list: BackupList, files: [String: String]) throws {
    let zip = try ZipWriter(url: file)
    for (name, text) in files { try zip.add(name, Data(text.utf8)) }
    try zip.add(BackupList.fileName, NoteFileStore.encoder.encode(list))
    try zip.finish()
  }

  private actor Received {
    private(set) var answers: [UUID: Data] = [:]
    func keep(_ data: Data, for id: UUID) { answers[id] = data }
  }
}
