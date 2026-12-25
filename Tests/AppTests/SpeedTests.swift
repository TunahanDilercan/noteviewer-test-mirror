import Core
import Foundation
import Persistence
import ReaderKit
import SwiftData
import Testing

@testable import HTMLAIViewer

/// How long the app takes with a library and a note far larger than usual. The times are
/// printed ("SPEED") and compared from run to run; the limits are wide, because the test
/// machine is slower than a phone, and only catch work that grows out of proportion.
@MainActor
@Suite("Speed", .serialized)
struct SpeedTests {
  private static let noteCount = 1000

  private func measure(
    _ name: String, limit: Duration, _ work: () async throws -> Void
  ) async rethrows {
    let start = ContinuousClock.now
    try await work()
    let time = ContinuousClock.now - start
    let milliseconds = time / .milliseconds(1)
    let line =
      "SPEED | \(name) | \(milliseconds.formatted(.number.precision(.fractionLength(1)))) ms\n"
    FileHandle.standardOutput.write(Data(line.utf8))
    #expect(time < limit, "\(name)")
  }

  /// A library on disk, as it is found at launch: new objects, nothing in memory.
  private func library(in folder: URL) throws -> AppDependencies {
    let container = try ModelContainer.notes(at: folder.appending(path: "notes.store"))
    return AppDependencies(
      repository: SwiftDataNoteRepository.make(container: container),
      files: NoteFileStore(root: folder.appending(path: "Notes")), inbox: nil,
      pro: ProStore(isEnabled: false), reminders: ReviewReminders(center: SystemReminderCenter()))
  }

  @Test("Launch with a thousand notes")
  func launch() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "Speed-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let filled = try library(in: folder)
    let html = "<!DOCTYPE html><html><body>x</body></html>"
    for index in 0..<Self.noteCount {
      let note = NoteSummary(title: "Note \(index)", source: .paste, byteSize: html.utf8.count)
      try filled.files.create(
        id: note.id, original: Data(html.utf8), render: html,
        meta: NoteMeta(note, deliveryID: nil))
      try await filled.repository.insert(note, deliveryID: nil)
    }

    let opened = try library(in: folder)
    let model = LibraryModel(dependencies: opened, router: AppRouter())
    await measure("repair", limit: .seconds(10)) {
      let report = await opened.reconcileOnce()
      #expect(report == ReconcileReport())
    }
    try await measure("read the list", limit: .seconds(5)) {
      let notes = try await opened.repository.allNotes()
      #expect(notes.count == Self.noteCount)
    }
    await measure("start to finish", limit: .seconds(20)) { await model.start() }
    #expect(model.notes.count == Self.noteCount)
    await measure("handwriting marks", limit: .seconds(10)) {
      await opened.loadInkMarks(for: model.notes.map(\.id))
    }
    model.searchText = "note 99"
    await measure("one search letter", limit: .seconds(1)) {
      #expect(model.visibleNotes.count == 11)
    }
  }

  @Test("The system's search with a thousand notes")
  func systemSearch() async throws {
    let index = SystemSearchIndex()
    let titles = Dictionary(
      uniqueKeysWithValues: (0..<Self.noteCount).map { (UUID(), "Note \($0)") })
    try await measure("search: add all", limit: .seconds(30)) { try await index.add(titles) }
    try await measure("search: remove all", limit: .seconds(30)) { try await index.removeAll() }
  }

  @Test("A note of seven megabytes, most of it one picture")
  func largeNote() async throws {
    let picture = String(repeating: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB", count: 7 * 32_768)
    let html =
      "<!DOCTYPE html><html><head><title>Large</title></head><body><p>x</p>"
      + "<img alt=\"\" src=\"data:image/png;base64,\(picture)\"></body></html>"
    let dependencies = AppDependencies.inMemory()
    let model = LibraryModel(dependencies: dependencies, router: AppRouter())
    await measure("add a 7 MB note", limit: .seconds(5)) {
      let isAdded = await model.importPasted(html)
      #expect(isAdded)
    }
    #expect(model.notes.map(\.title) == ["Large"])
  }

  @Test("First use of the note's web storage")
  func webStorage() async {
    await measure("list web storage", limit: .seconds(30)) { _ = await NoteWebData.storedIDs() }
    await measure("content rules", limit: .seconds(30)) {
      let rules = try? await ContentRules.offline()
      #expect(rules != nil)
    }
  }
}
