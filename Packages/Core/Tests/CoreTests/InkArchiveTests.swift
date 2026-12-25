import Foundation
import Testing

@testable import Core

/// Handwriting from a backup is stored only when the app could have written it itself.
@Suite("Handwriting from a backup")
struct InkArchiveTests {
  private let note = UUID()
  private let copy = UUID()

  private func page(_ file: String, revision: Int = 3, order: Int? = 1) -> InkManifest.Page {
    InkManifest.Page(revision: revision, file: file, writtenOrder: order)
  }

  private func files(
    pages: [String: InkManifest.Page]? = nil, pageCount: Int = 2, width: Double = 595,
    format: Int = 1, noteID: UUID? = nil, more: [String: Data] = [:]
  ) throws -> [String: Data] {
    let manifest = InkManifest(
      format: format,
      workingCopy: InkWorkingCopy(
        id: copy, noteID: noteID ?? note, pageCount: pageCount,
        pageSize: InkSize(width: width, height: 842),
        createdAt: Date(timeIntervalSince1970: 0)),
      pages: pages ?? ["0": page("a.drawing")])
    var files = [
      InkArchive.manifestName: try JSONEncoder().encode(manifest),
      "\(copy.uuidString).pdf": Data("PDF".utf8), "a.drawing": Data("ink".utf8),
    ]
    files.merge(more) { $1 }
    return files
  }

  @Test("What the app wrote passes unchanged; leftovers are not taken along")
  func sound() throws {
    let kept = InkRecoveredCopy(
      page: InkPageID(noteID: note, workingCopyID: copy, pageIndex: 1), milliseconds: 1_700_000)
    let good = try files(more: ["recovered/\(kept.fileName)": Data("old".utf8)])
    #expect(InkArchive.checked(good, from: note, for: note) == good)
    let leftover = try files(more: ["b.drawing": Data("x".utf8), "recovered/x.drawing": Data()])
    #expect(InkArchive.checked(leftover, from: note, for: note)?.count == 3)
  }

  @Test("Handwriting can move to a copy of the note")
  func moves() throws {
    let target = UUID()
    let moved = try #require(InkArchive.checked(files(), from: note, for: target))
    let data = try #require(moved[InkArchive.manifestName])
    let manifest = try JSONDecoder().decode(InkManifest.self, from: data)
    #expect(manifest.workingCopy.noteID == target)
    #expect(manifest.workingCopy.id == copy)
  }

  @Test(
    "A page's file is a plain name that is in the backup",
    arguments: [
      "../../other/original.html", "../a.drawing", "/etc/a.drawing", "missing.drawing",
      "manifest.json", "recovered/a.drawing", "", ".drawing",
    ])
  func fileNames(name: String) throws {
    let crafted = try files(pages: ["0": page(name)], more: [name: Data("x".utf8)])
    let result = InkArchive.checked(crafted, from: note, for: note)
    if name == "missing.drawing" {
      #expect(try InkArchive.checked(files(pages: ["0": page(name)]), from: note, for: note) == nil)
    } else {
      #expect(result == nil)
    }
  }

  @Test("Numbers that would stop the app are refused")
  func numbers() throws {
    let drawing = "a.drawing"
    let crafted = try [
      files(pageCount: -1), files(pageCount: 0), files(pageCount: .max), files(width: -5),
      files(width: 1e300), files(format: 2), files(noteID: UUID()),
      files(pages: ["9": page(drawing)]), files(pages: ["-1": page(drawing)]),
      files(pages: ["00": page(drawing)]), files(pages: ["0": page(drawing, revision: .max)]),
      files(pages: ["0": page(drawing, revision: 0)]),
      files(pages: ["0": page(drawing, order: .max)]),
      files(pages: ["0": page(drawing), "1": page(drawing)]),
    ]
    for (index, files) in crafted.enumerated() {
      #expect(InkArchive.checked(files, from: note, for: note) == nil, "case \(index)")
    }
  }

  @Test("A kept drawing with an impossible date is left out, the rest stays")
  func recoveredDates() throws {
    let name = "recovered/\(copy.uuidString)-p0-\(Int64.max)-\(UUID().uuidString).drawing"
    let result = try InkArchive.checked(files(more: [name: Data([1])]), from: note, for: note)
    #expect(result?.count == 3)
  }

  @Test("A page to write on without any writing is blank")
  func blank() throws {
    #expect(InkArchive.isBlank([:]))
    #expect(try InkArchive.isBlank(files(pages: [:])))
    #expect(try InkArchive.isBlank(files(pages: ["0": page("a.drawing", order: 0)])))
    #expect(try !InkArchive.isBlank(files()))
    #expect(try !InkArchive.isBlank(files(pages: ["0": page("a.drawing", order: nil)])))
    #expect(try !InkArchive.isBlank(files(pages: [:], more: ["recovered/x.drawing": Data([1])])))
    #expect(!InkArchive.isBlank([InkArchive.manifestName: Data("damaged".utf8)]))
  }
}
