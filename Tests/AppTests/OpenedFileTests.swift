import Core
import Foundation
import Testing

@testable import HTMLAIViewer

/// Files other apps hand over that cannot be read ("Open in"). The queue around them is
/// tested in Core (`LibraryOpenerTests`).
@MainActor
@Suite("Opened files")
struct OpenedFileTests {
  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "OpenedFileTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  private func write(_ name: String, permissions: Int = 0o600) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: name)
    try Data("<!DOCTYPE html><title>Cells</title><p>Cells</p>".utf8).write(to: url)
    try FileManager.default.setAttributes(
      [.posixPermissions: permissions], ofItemAtPath: url.path(percentEncoded: false))
    return url
  }

  @Test("A locked file is tried again, says so, and is given up on the last try")
  func lockedFile() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let locked = try write("locked.html", permissions: 0o000)
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory([]), router: router)

    let first = await model.importFile(at: locked, source: .openIn)
    #expect(first == .unreadable)
    #expect(router.presentedError?.error.message == UserFacingError.openFailure.message)

    let last = await model.importFile(at: locked, source: .openIn, isLastTry: true)
    #expect(last == .rejected)
    #expect(model.notes.isEmpty)
  }

  @Test("A folder and a file that is gone are given up at once")
  func neverReadable() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try write("other.html")
    let model = LibraryModel(dependencies: .inMemory([]), router: AppRouter())
    for url in [folder, folder.appending(path: "gone.html")] {
      let outcome = await model.importFile(at: url, source: .openIn)
      #expect(outcome == .rejected, "\(url.lastPathComponent)")
    }
  }

  @Test("A file from another folder is saved and left where it is")
  func readableFile() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = try write("cells.html")
    let model = LibraryModel(dependencies: .inMemory([]), router: AppRouter())
    let outcome = await model.importFile(at: url, source: .openIn)
    #expect(outcome == .saved)
    #expect(model.notes.map(\.title) == ["Cells"])
    #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
  }
}
