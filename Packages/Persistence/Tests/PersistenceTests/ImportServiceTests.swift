import Core
import Foundation
import Testing

@testable import Persistence

@Suite("ImportService")
struct ImportServiceTests {
  let temp = TemporaryDirectory()
  let repository = InMemoryNoteRepository()
  var files: NoteFileStore { NoteFileStore(root: temp.url) }

  func service(maxBytes: Int = DocumentDecoder.defaultMaxBytes) -> ImportService {
    ImportService(repository: repository, files: files, maxBytes: maxBytes)
  }

  @Test("A file import stores the original bytes, a sandboxed render copy and a record")
  func fileImport() async throws {
    let bytes = Data(Samples.quiz.utf8)
    let note = try await service().importNote(
      ImportRequest(payload: .file(bytes, filename: "mitoz.html"), source: .openIn))

    #expect(note.title == "Mitoz Testi")
    #expect(note.language == "tr")
    #expect(note.originalFilename == "mitoz.html")
    #expect(try files.original(id: note.id) == bytes)
    let render = try String(contentsOf: files.renderURL(for: note.id), encoding: .utf8)
    #expect(render.contains("Content-Security-Policy"))
    #expect(await repository.note(id: note.id) == note)
  }

  @Test("A file with content after </html> is stored and shared byte for byte")
  func fileBytesPreserved() async throws {
    // LF, a trailing comment, then a real CRLF (0x0D 0x0A) at the very end.
    let bytes =
      Data(Samples.quiz.utf8) + Data([0x0A])
      + Data("<!-- exported by an AI tool -->".utf8) + Data([0x0D, 0x0A])
    #expect(bytes.suffix(2) == Data([0x0D, 0x0A]))
    let note = try await service().importNote(
      ImportRequest(payload: .file(bytes, filename: "note.html"), source: .openIn))
    #expect(try files.original(id: note.id) == bytes)
    #expect(note.byteSize == bytes.count)
  }

  @Test("Two files with the same name become two notes")
  func sameNameTwice() async throws {
    let request = ImportRequest(
      payload: .file(Data(Samples.quiz.utf8), filename: "ders.html"), source: .openIn)
    let first = try await service().importNote(request)
    let second = try await service().importNote(request)
    #expect(first.id != second.id)
    #expect(await repository.allIDs().count == 2)
  }

  @Test("Pasted AI answers keep only the clean document as the original")
  func pastedAnswer() async throws {
    let answer = "Here is your page:\n```html\n\(Samples.quiz)\n```\nGood luck!"
    let note = try await service().importNote(
      ImportRequest(payload: .text(answer), source: .paste))
    let original = try #require(String(data: try files.original(id: note.id), encoding: .utf8))
    #expect(original.hasPrefix("<!DOCTYPE html>"))
    #expect(!original.contains("Good luck"))
  }

  @Test("Non-HTML content is rejected with its kind and leaves nothing behind")
  func rejectsJSX() async throws {
    let jsx = "import React from 'react';\nexport default function App() { return <div/> }"
    await #expect(throws: ImportError.content(.notHTMLDocument(kind: .jsxSource))) {
      try await service().importNote(ImportRequest(payload: .text(jsx), source: .paste))
    }
    #expect(try files.storedIDs().isEmpty)
    #expect(await repository.allIDs().isEmpty)
  }

  @Test("Empty and oversized input map to Core errors")
  func emptyAndTooLarge() async throws {
    await #expect(throws: ImportError.content(.emptyInput)) {
      try await service().importNote(ImportRequest(payload: .text("  "), source: .paste))
    }
    await #expect(
      throws: ImportError.content(.tooLarge(byteCount: Samples.quiz.utf8.count, limit: 10))
    ) {
      try await service(maxBytes: 10).importNote(
        ImportRequest(payload: .text(Samples.quiz), source: .paste))
    }
  }

  @Test("The same delivery imported twice returns the same note")
  func idempotentDelivery() async throws {
    let delivery = UUID()
    let request = ImportRequest(
      payload: .file(Data(Samples.quiz.utf8), filename: nil), source: .shareExtension,
      deliveryID: delivery)
    let first = try await service().importNote(request)
    let second = try await service().importNote(request)
    #expect(first.id == second.id)
    #expect(await repository.allIDs() == [first.id])
  }

  @Test("Notes that pull CDN libraries are flagged as needing the network")
  func flagsNetwork() async throws {
    let note = try await service().importNote(
      ImportRequest(payload: .text(Samples.cdn), source: .paste))
    #expect(note.requiresNetwork)
    #expect(note.title.isEmpty)
  }
}
