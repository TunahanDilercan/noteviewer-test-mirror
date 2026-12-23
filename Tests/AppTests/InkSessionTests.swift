import Core
import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

/// How the app hands out ink sessions. Saving, loading and conflicts are tested in Core
/// (`InkSessionTests`, runs on Linux).
@MainActor
@Suite("Ink sessions in the app")
struct AppInkSessionTests {
  private let pdf = Data("%PDF-1.7 working copy".utf8)
  private let a4 = InkSize(width: 595.2, height: 841.8)

  @Test("Two windows on the same note share one session and see each other's strokes")
  func windowsShareSession() async throws {
    let note = NoteSummary(title: "Ink", source: .paste, byteSize: 1)
    let dependencies = AppDependencies.inMemory([note])
    let noteID = note.id
    let windowA = dependencies.inkSession(for: noteID)
    let windowB = dependencies.inkSession(for: noteID)
    #expect(windowA === windowB)

    await windowA.load()
    try await windowA.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    let canvasA = UUID()
    let canvasB = UUID()
    var seenByA: [Data] = []
    var seenByB: [Data] = []
    windowA.addListener(canvasA) { _, data in seenByA.append(data) }
    windowA.addListener(canvasB) { _, data in seenByB.append(data) }

    windowA.update(page: 0, drawing: Data("from A".utf8), from: canvasA)
    #expect(seenByA.isEmpty, "a canvas is not told about its own stroke")
    #expect(seenByB == [Data("from A".utf8)])
    await windowA.flush()
  }

  @Test("Notes with the same title keep separate ink")
  func sameTitleNotesStayApart() async throws {
    let first = NoteSummary(title: "Biology", source: .paste, byteSize: 1)
    let second = NoteSummary(title: "Biology", source: .paste, byteSize: 1)
    let dependencies = AppDependencies.inMemory([first, second])
    let inkA = dependencies.inkSession(for: first.id)
    await inkA.load()
    try await inkA.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    inkA.update(page: 0, drawing: Data("A".utf8), from: UUID())
    await inkA.flush()

    let inkB = dependencies.inkSession(for: second.id)
    await inkB.load()
    #expect(inkB.workingCopy == nil)
    #expect(
      dependencies.files.inkDirectory(for: first.id)
        != dependencies.files.inkDirectory(for: second.id))
  }

  @Test("Deleting the note stops its ink session from writing")
  func deleteClosesSession() async throws {
    let note = NoteSummary(title: "Ink", source: .paste, byteSize: 1)
    let dependencies = AppDependencies.inMemory([note])
    let noteID = note.id
    let session = dependencies.inkSession(for: noteID)
    await session.load()
    try await session.createWorkingCopy(document: pdf, pageCount: 1, pageSize: a4)
    try await dependencies.delete(noteID)
    session.update(page: 0, drawing: Data("late".utf8), from: UUID())
    #expect(!session.hasUnsavedChanges)
    #expect(dependencies.inkSession(for: noteID) !== session)
  }
}
