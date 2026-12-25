import Core
import Foundation
import Testing

@testable import Persistence

/// A device with its own notes.
struct BackupDevice {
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
