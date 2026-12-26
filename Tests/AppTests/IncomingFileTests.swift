import Core
import Foundation
import Testing

@testable import HTMLAIViewer

/// Reading a file that another app handed over, and the names files go out under.
@MainActor
@Suite("Incoming and outgoing files")
struct IncomingFileTests {
  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "Incoming-\(UUID().uuidString)", directoryHint: .isDirectory)

  private func file(_ name: String, _ data: Data) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: name)
    try data.write(to: url)
    return url
  }

  @Test("A file is read byte for byte, under its own name")
  func reads() async throws {
    let data = Data("<!DOCTYPE html><p>şekil</p>".utf8)
    let loaded = try await FileLoader.load(file("Mitoz ve Mayoz (2).html", data), maxBytes: 1000)
    #expect(loaded.data == data)
    #expect(loaded.name == "Mitoz ve Mayoz (2).html")
  }

  @Test("A file over the limit is refused before it is read; one at the limit opens")
  func limit() async throws {
    let url = try file("big.html", Data(repeating: 0x61, count: 101))
    await #expect(throws: CoreError.tooLarge(byteCount: 101, limit: 100)) {
      try await FileLoader.load(url, maxBytes: 100)
    }
    #expect(try await FileLoader.load(url, maxBytes: 101).data.count == 101)
  }

  @Test("A file that is gone, and a folder named like a note, are errors")
  func unreadable() async throws {
    let url = try file("a.html", Data())
    let missing = folder.appending(path: "gone.html")
    let directory = folder.appending(path: "folder.html", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    await #expect(throws: (any Error).self) { try await FileLoader.load(missing, maxBytes: 100) }
    await #expect(throws: (any Error).self) { try await FileLoader.load(directory, maxBytes: 100) }
    #expect(try await FileLoader.load(url, maxBytes: 100).data.isEmpty)
  }

  @Test("What was dropped is thrown away with its folder, and only that")
  func droppedNote() async throws {
    let url = try file("dropped.html", Data("x".utf8))
    await DroppedNote(url: url).discard()
    #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    #expect(FileManager.default.fileExists(atPath: URL.temporaryDirectory.path()))
  }

  /// With 120 letters of three bytes the old name had 360 bytes; writing it failed.
  @Test("A PDF of a note with a very long Japanese or Hindi title can be written")
  func longTitle() async throws {
    for letter in ["光", "क्षि", "ع"] {
      let title = String(repeating: letter, count: 120)
      let base = SharedFileName.base(nil, title: title)
      let filename = SharedFileName.pdf(
        phrase: String(localized: .Reader.inkMarkedFilename(base)))
      let url = try await PDFExportLocation.write(Data("%PDF".utf8), filename: filename)
      #expect(url.lastPathComponent.hasPrefix(letter))
      #expect(try Data(contentsOf: url) == Data("%PDF".utf8))
      try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
  }
}
