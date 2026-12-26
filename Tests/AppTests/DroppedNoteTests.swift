import Foundation
import Testing

@testable import HTMLAIViewer

/// A note dragged in from Files or another app. The system's own copy is gone when the drop
/// ends; ours must last until the note is in the library, and no longer.
@MainActor
@Suite("Dropped notes")
struct DroppedNoteTests {
  private struct Unreadable: Error {}

  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "DroppedNoteTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  private func write(_ name: String) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: name)
    try Data("<!DOCTYPE html><title>Cells</title><p>Cells</p>".utf8).write(to: url)
    return url
  }

  /// The way the system hands a dragged file to the drop area.
  private nonisolated static func drop(_ file: URL) async throws -> DroppedNote {
    guard let provider = NSItemProvider(contentsOf: file) else { throw Unreadable() }
    return try await withCheckedThrowingContinuation { continuation in
      _ = provider.loadTransferable(type: DroppedNote.self) { continuation.resume(with: $0) }
    }
  }

  @Test("An HTML or text file is kept, imported and cleaned up", arguments: ["html", "txt"])
  func dropped(fileExtension: String) async throws {
    let file = try write("cells.\(fileExtension)")
    let note = try await Self.drop(file)
    try FileManager.default.removeItem(at: folder)
    #expect(exists(note.url), "outlives the file it came from")

    let model = LibraryModel(dependencies: .inMemory([]), router: AppRouter())
    let outcome = await model.importFile(at: note.url, source: .filePicker)
    #expect(outcome == .saved)
    #expect(model.notes.map(\.title) == ["Cells"])

    await note.discard()
    #expect(!exists(note.url.deletingLastPathComponent()))
  }

  @Test("A picture is not taken for a note")
  func picture() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = try write("cells.png")
    let note = try? await Self.drop(file)
    #expect(note?.url == nil)
  }

  private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }
}
