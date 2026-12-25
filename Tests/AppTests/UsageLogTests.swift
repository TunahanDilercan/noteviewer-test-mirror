import Core
import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

/// The counts a user can add to a feedback email: kept on the device, about the right
/// things, and gone with the note.
@MainActor
@Suite("Usage log")
struct UsageLogTests {
  private func library() -> (LibraryModel, AppDependencies) {
    let dependencies = AppDependencies.inMemory()
    return (LibraryModel(dependencies: dependencies, router: AppRouter()), dependencies)
  }

  private let page = "<!DOCTYPE html><html><head><title>Cell</title></head><body>A</body></html>"

  @Test("Notes and refused text are counted by where they came from and why")
  func imports() async {
    let (model, dependencies) = library()
    #expect(dependencies.usage.counts.report.isEmpty)

    #expect(await model.importPasted(page))
    #expect(await model.importPasted(page, from: .ownPrompt))
    await model.importSample()
    #expect(await !model.importPasted("Just some words"))

    let lines = dependencies.usage.counts.report.split(separator: "\n")
    #expect(lines.contains("addedPasted: 1"))
    #expect(lines.contains("addedOwnPrompt: 1"))
    #expect(lines.contains("addedSample: 1"))
    #expect(lines.contains("failedPlainText: 1"))
    #expect(!dependencies.usage.counts.report.contains("Cell"), "no title is kept")
  }

  @Test("A note that misses something is counted with the library's name only")
  func missingLibrary() async throws {
    let (_, dependencies) = library()
    let html = """
      <!DOCTYPE html><html><head><title>Cell</title>
      <script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>
      </head><body><img src="https://example.com/private.png"></body></html>
      """
    let note = try await dependencies.importer.importNote(
      ImportRequest(payload: .text(html), source: .openIn))
    let counting = dependencies.usage.added(note, from: .received, files: dependencies.files)
    await counting?.value

    let report = dependencies.usage.counts.report
    #expect(report == "addedReceived: 1\nmissing mermaid: 1\nmissing other: 1")
  }

  @Test("Counts outlive the app; deleting a note leaves nothing about it")
  func stored() async throws {
    let suite = "UsageLogTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let id = UUID()

    UsageLog(defaults: defaults).count { $0.added(id, from: .received) }
    let next = UsageLog(defaults: defaults)
    #expect(next.counts.report == "addedReceived: 1")
    let kept = try #require(defaults.data(forKey: "usageCounts"))
    #expect(String(decoding: kept, as: UTF8.self).contains(id.uuidString))

    next.count { $0.forget(id) }
    let left = try #require(defaults.data(forKey: "usageCounts"))
    #expect(!String(decoding: left, as: UTF8.self).contains(id.uuidString))
    #expect(UsageLog(defaults: defaults).counts.report == "addedReceived: 1")
  }

  @Test("Deleting in the library forgets the note in the counts too")
  func deleted() async throws {
    let (model, dependencies) = library()
    #expect(await model.importPasted(page))
    let id = try #require(model.notes.first?.id)
    await model.delete(id)
    var empty = dependencies.usage.counts
    empty.forget(id)
    #expect(empty == dependencies.usage.counts, "nothing was left to forget")
  }

  @Test("Several PDFs in one visit are counted once more; the offer and a purchase too")
  func pdfAndPro() {
    let (_, dependencies) = library()
    dependencies.usage.madePDF()
    dependencies.usage.madePDF()
    dependencies.usage.madePDF()
    dependencies.pro.wasShown()
    dependencies.pro.onOffer?(true)
    #expect(
      dependencies.usage.counts.report
        == "pdfMade: 3\nseveralPDFsInOneVisit: 1\nproShown: 1\nproBought: 1")
  }
}
