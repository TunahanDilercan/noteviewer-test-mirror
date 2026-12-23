import Foundation
import Testing

@testable import HTMLAIViewer

@Suite("Reader files")
struct ReaderFilesTests {
  @Test("Two exports with the same title get separate folders and keep the file name")
  func pdfPathsAreUnique() throws {
    let base = FileManager.default.temporaryDirectory
      .appending(path: "PDFTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: base) }

    let first = try PDFExportLocation.makeURL(filename: "Mitoz Testi.pdf", in: base)
    let second = try PDFExportLocation.makeURL(filename: "Mitoz Testi.pdf", in: base)

    #expect(first != second)
    #expect(first.lastPathComponent == "Mitoz Testi.pdf")
    #expect(second.lastPathComponent == "Mitoz Testi.pdf")
    #expect(FileManager.default.fileExists(atPath: first.deletingLastPathComponent().path()))
  }

  @Test("PDFs of earlier launches are removed, and nothing else is")
  func removesOldExports() async throws {
    let base = FileManager.default.temporaryDirectory
      .appending(path: "PDFTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: base) }
    let exported = try PDFExportLocation.makeURL(filename: "Mitoz.pdf", in: base)
    try Data("%PDF".utf8).write(to: exported)
    let other = base.appending(path: "PDF-notes.txt")
    try Data("x".utf8).write(to: other)

    await PDFExportLocation.removeOld(in: base)
    #expect(FileManager.default.fileExists(atPath: exported.path()), "made in this launch")

    await PDFExportLocation.removeOld(in: base, keeping: UUID())
    #expect(!FileManager.default.fileExists(atPath: exported.path()))
    #expect(FileManager.default.fileExists(atPath: other.path()))
  }

  @Test("Writing an empty PDF is an error, not a silent no-op")
  func emptyPDFFails() async {
    await #expect(throws: PDFExportError.self) {
      _ = try await PDFExportLocation.write(Data(), filename: "Empty.pdf")
    }
  }

  @Test("A written PDF keeps its bytes and name")
  func writesPDF() async throws {
    let data = Data("%PDF-1.7 test".utf8)
    let url = try await PDFExportLocation.write(data, filename: "Note.pdf")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    #expect(try Data(contentsOf: url) == data)
    #expect(url.lastPathComponent == "Note.pdf")
  }
}
