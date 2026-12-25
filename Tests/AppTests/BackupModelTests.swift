import Core
import Foundation
import Persistence
import ReaderKit
import Testing
import WebKit

@testable import HTMLAIViewer

@MainActor
@Suite("Backup")
struct BackupModelTests {
  private func addNote(_ body: String, to app: AppDependencies) async throws -> NoteSummary {
    let html = "<!DOCTYPE html><html><head><title>Q</title></head><body>\(body)</body></html>"
    return try await app.importer.importNote(ImportRequest(payload: .text(html), source: .paste))
  }

  @Test("A backup restored on another device brings the notes, once")
  func roundTrip() async throws {
    let old = AppDependencies.inMemory()
    let note = try await addNote("One", to: old)
    let file = try #require(await BackupModel(dependencies: old).make())
    defer { try? FileManager.default.removeItem(at: file) }
    #expect(file.pathExtension == "zip")

    let new = AppDependencies.inMemory()
    let model = BackupModel(dependencies: new)
    await model.restore(from: file)
    #expect(
      model.outcome == .restored(added: 1, kept: 0, failed: 0, withoutAnswers: 0, withoutInk: 0))
    #expect(try await new.repository.allNotes().map(\.id) == [note.id])
    await model.restore(from: file)
    #expect(
      model.outcome == .restored(added: 0, kept: 1, failed: 0, withoutAnswers: 0, withoutInk: 0))
    #expect(model.work == nil)
  }

  /// A session made before the restore knows of no writing and would never save: every
  /// window that shows the note has to leave it.
  @Test("Notes that got something back are announced to every window")
  func completedNotesAreAnnounced() async {
    let app = AppDependencies.inMemory()
    let id = UUID()
    let before = app.inkSession(for: id)
    await app.notesWereRestored(added: [], completed: [id])
    #expect(app.completedNotes.latest?.noteIDs == [id])
    #expect(app.inkSession(for: id) !== before)
    await app.notesWereRestored(added: [UUID()], completed: [])
    #expect(app.completedNotes.latest?.number == 1)
  }

  @Test("A file that is no backup says so and changes nothing")
  func notABackup() async throws {
    let app = AppDependencies.inMemory()
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).zip")
    try Data("not a zip".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let model = BackupModel(dependencies: app)
    await model.restore(from: file)
    #expect(model.outcome == .notABackup)
    #expect(try await app.repository.allNotes().isEmpty)
  }

  @Test("The file is named after the app and the day")
  func filename() throws {
    let day = try #require(
      Calendar(identifier: .gregorian).date(
        from: DateComponents(year: 2026, month: 3, day: 7, hour: 12)))
    #expect(BackupModel.filename(now: day).hasSuffix("-2026-03-07.zip"))
  }

  /// Answers live in WebKit under the note's id; here the note is erased in between, as on
  /// a new device.
  @Test("Saved quiz answers come back with the note")
  func answersComeBack() async throws {
    let noteID = UUID()
    let html = "<!DOCTYPE html><html><body><p>Quiz</p></body></html>"
    let first = try await HostedReader(html: html, noteID: noteID)
    try await waitUntilLoaded(first)
    _ = try await first.webView?.answer(to: "localStorage.setItem('answer', 'B'); true")
    let saved = try await NoteWebData.answers(for: noteID)
    first.close()
    try await NoteWebData.remove(for: noteID)

    try await NoteWebData.restoreAnswers(saved, for: noteID)
    let second = try await HostedReader(html: html, noteID: noteID)
    try await waitUntilLoaded(second)
    let answer = try await second.webView?.answer(to: "localStorage.getItem('answer') || 'none'")
    second.close()
    #expect(answer == "B")
    try? await NoteWebData.remove(for: noteID)
  }

  private func waitUntilLoaded(_ reader: HostedReader) async throws {
    let deadline = Date.now.addingTimeInterval(60)
    while !reader.events.contains(.loaded), Date.now < deadline {
      try await Task.sleep(for: .milliseconds(100))
    }
    try #require(reader.events.contains(.loaded))
  }
}
