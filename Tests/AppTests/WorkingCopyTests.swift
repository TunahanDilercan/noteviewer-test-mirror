import Core
import Foundation
import PDFKit
import ReaderKit
import Testing

@testable import HTMLAIViewer

/// Pressing Write, and the small parts of the writing screen.
@MainActor
@Suite("Making the pages to write on")
struct WorkingCopyTests {
  private let html = "<!DOCTYPE html><html><body><p>Page</p></body></html>"

  private func session() async -> InkSession {
    let folder = URL.temporaryDirectory.appending(path: "Copy-\(UUID().uuidString)")
    let session = InkSession(noteID: UUID(), store: InkStore(directory: folder))
    await session.load()
    return session
  }

  /// The waiting itself is in `WritingPlaceTests`.
  @Test("The pages are laid out only once, so the ink stays on the same diagram")
  func reuses() async throws {
    let reader = try await HostedReader(html: html)
    defer { reader.close() }
    let session = await session()
    let isReady = await session.prepareWorkingCopy(
      from: reader.controller, patience: .seconds(60),
      page: { reader.events.contains(.loaded) ? .loaded : .loading })
    try #require(isReady)
    #expect(session.canOpenPages)
    let copy = try #require(session.workingCopy)

    // Even if the live page fails later: the copy with the writing is there.
    let isStillReady = await session.prepareWorkingCopy(
      from: reader.controller, page: { .failed })
    #expect(isStillReady)
    #expect(session.workingCopy == copy)
  }

  @Test("Leaving the note while its page loads stops the waiting")
  func cancelled() async throws {
    let session = await session()
    let work = Task {
      await session.prepareWorkingCopy(
        from: ReaderController(), patience: .seconds(60), page: { .loading })
    }
    try await Task.sleep(for: .milliseconds(200))
    work.cancel()
    let started = ContinuousClock.now
    let isReady = await work.value
    #expect(!isReady)
    #expect(ContinuousClock.now - started < .seconds(10))
  }

  @Test("Damaged pages are noticed; they would look as if the writing were gone")
  func damagedPages() async throws {
    let session = await session()
    #expect(!session.canOpenPages, "nothing was written yet")
    try await session.createWorkingCopy(
      document: Data("not a PDF".utf8), pageCount: 1, pageSize: InkSize(width: 595, height: 842))
    #expect(!session.canOpenPages)
  }

  @Test("The system's undo buttons change the note's own history")
  func undoManager() {
    let manager = InkUndoManager()
    #expect(!manager.canUndo && !manager.canRedo)
    var steps: [String] = []
    manager.canUndoStep = { true }
    manager.canRedoStep = { true }
    manager.undoStep = { steps.append("undo") }
    manager.redoStep = { steps.append("redo") }
    #expect(manager.canUndo && manager.canRedo)
    manager.undo()
    manager.redo()
    #expect(steps == ["undo", "redo"])
    // PencilKit registers its own steps; they belong to a canvas that may be gone.
    #expect(!manager.isUndoRegistrationEnabled)
  }

  @Test("What is not set in the build's settings is not offered")
  func contacts() {
    let contacts = SupportContacts(bundle: Bundle(for: BundleMarker.self))
    #expect(contacts.privacyPolicy == nil)
    #expect(contacts.mail == nil)
    let app = SupportContacts()
    #expect(app.version.wholeMatch(of: /\d+(\.\d+)+ \(\d+\)/) != nil, "\(app.version)")
    #expect(app.privacyPolicy.map { $0.scheme == "https" } ?? true)
  }

  private final class BundleMarker {}
}
