import Foundation
import Testing

@testable import Core

/// `samples/showcase`: eleven notes that use what a page can do. Each has to come in through
/// the real import path, work without a network and give text for a quiz.
@Suite("Showcase notes")
struct ShowcaseTests {
  static let files: [URL] = {
    let folder = CorpusTests.directory.deletingLastPathComponent().appending(path: "showcase")
    let all = try? FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
    return (all ?? []).filter { $0.pathExtension == "html" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }()

  @Test("All of them are there")
  func count() {
    #expect(Self.files.count == 11)
  }

  @Test("Opens offline, in Turkish, with a title and text to learn from", arguments: files)
  func opens(file: URL) throws {
    let data = try Data(contentsOf: file)
    let note = try DocumentPreparer.prepare(.file(data, filename: file.lastPathComponent))
    #expect(note.original == data)
    #expect(note.language == "tr")
    #expect(!note.title.isEmpty)
    #expect(!note.requiresNetwork)
    let html = try DocumentDecoder.decode(data).text
    #expect(DependencyScanner.scan(html).isEmpty)
    #expect(DocumentInspector.hasViewport(html))
    // Scripts draw the rest; the quiz screen shows what it has.
    #expect(ReadableText(html: html).text.count > 500)
  }
}
