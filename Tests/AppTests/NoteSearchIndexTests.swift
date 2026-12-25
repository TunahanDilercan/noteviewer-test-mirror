import Core
import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

@MainActor
@Suite("Notes in the system's search")
struct NoteSearchIndexTests {
  /// What the system would know.
  private actor FakeIndex: SearchIndex {
    private(set) var titles: [UUID: String]
    private(set) var additions = 0
    private var failures: Int

    init(_ titles: [UUID: String] = [:], failures: Int = 0) {
      self.titles = titles
      self.failures = failures
    }

    func add(_ new: [UUID: String]) throws {
      if failures > 0 {
        failures -= 1
        throw CocoaError(.fileWriteUnknown)
      }
      additions += new.count
      titles.merge(new) { $1 }
    }

    func remove(_ ids: [UUID]) { ids.forEach { titles[$0] = nil } }
    func removeAll() { titles = [:] }
  }

  private func note(_ title: String, id: UUID = UUID()) -> NoteSummary {
    NoteSummary(id: id, title: title, source: .paste, byteSize: 1)
  }

  @Test("Added, renamed and deleted notes are followed; what is right is not sent again")
  func follows() async {
    let system = FakeIndex([UUID(): "Deleted while the app was ending"])
    let index = NoteSearchIndex(index: system)
    let first = note("Mitosis")
    let second = note("Derivatives")
    index.update([first, second])
    await index.finish()
    #expect(await system.titles == [first.id: "Mitosis", second.id: "Derivatives"])

    index.update([note("Mitosis 2", id: first.id), second])
    await index.finish()
    #expect(await system.titles[first.id] == "Mitosis 2")
    #expect(await system.additions == 3)

    index.update([second])
    await index.finish()
    #expect(await system.titles == [second.id: "Derivatives"])
  }

  @Test("Changes that come while storing are not lost")
  func changesMeanwhile() async {
    let system = FakeIndex()
    let index = NoteSearchIndex(index: system)
    let kept = note("Kept")
    index.update([kept, note("Gone")])
    index.update([kept])
    await index.finish()
    #expect(await system.titles == [kept.id: "Kept"])
  }

  @Test("After an error the next change stores everything")
  func recovers() async {
    let system = FakeIndex(failures: 1)
    let index = NoteSearchIndex(index: system)
    let first = note("One")
    index.update([first])
    await index.finish()
    #expect(await system.titles.isEmpty)
    let second = note("Two")
    index.update([first, second])
    await index.finish()
    #expect(await system.titles == [first.id: "One", second.id: "Two"])
  }

  @Test("The shortcut asks for the note opened last")
  func lastNote() async throws {
    let older = NoteSummary(
      title: "Older", source: .paste, byteSize: 1, createdAt: .now, lastOpenedAt: nil)
    let opened = NoteSummary(
      title: "Opened", source: .paste, byteSize: 1, createdAt: .now.addingTimeInterval(-900),
      lastOpenedAt: .now.addingTimeInterval(60))
    let model = LibraryModel(dependencies: .inMemory([older, opened]), router: AppRouter())
    #expect(model.note(for: .last) == nil)
    await model.reload()
    #expect(model.note(for: .last)?.id == opened.id)
    #expect(model.note(for: .note(older.id))?.id == older.id)
    #expect(model.note(for: .note(UUID())) == nil)

    _ = try await OpenLastNoteIntent().perform()
    #expect(NoteRequests.shared.waiting == .last)
    NoteRequests.shared.waiting = nil
  }
}
