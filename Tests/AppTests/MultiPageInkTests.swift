import Core
import PDFKit
import PencilKit
import Persistence
import Testing
import UIKit

@testable import HTMLAIViewer

/// docs/15 step 1 on a long note: ink belongs to its page. PDFKit hands out page
/// overlays only for pages on screen and drops them when they scroll away; the ink
/// must survive that and a reopen, on the same page, in page points.
@MainActor
@Suite("Ink on a multi-page note")
struct MultiPageInkTests {
  private let a4 = CGSize(width: 595.2, height: 841.8)

  private func workingCopy(pages: Int) -> Data {
    UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: a4)).pdfData { context in
      for _ in 0..<pages { context.beginPage() }
    }
  }

  private func stroke(from start: CGPoint, to end: CGPoint) -> PKStroke {
    let points = [start, end].map {
      PKStrokePoint(
        location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1,
        azimuth: 0, altitude: .pi / 2)
    }
    return PKStroke(
      ink: PKInk(.pen, color: .black),
      path: PKStrokePath(controlPoints: points, creationDate: .now))
  }

  private func overlay(
    _ coordinator: InkDocumentView.Coordinator, _ view: PDFView, page: PDFPage, width: CGFloat
  ) throws -> InkPageOverlay {
    let overlay = try #require(
      coordinator.pdfView(view, overlayViewFor: page) as? InkPageOverlay)
    overlay.frame = CGRect(x: 0, y: 0, width: width, height: width * a4.height / a4.width)
    overlay.layoutIfNeeded()
    return overlay
  }

  @Test("Ink on page 3 stays on page 3 after scrolling away and after reopening")
  func inkKeepsItsPage() async throws {
    let note = NoteSummary(title: "Ink", source: .paste, byteSize: 1)
    let dependencies = AppDependencies.inMemory([note])
    let noteID = note.id
    let session = dependencies.inkSession(for: noteID)
    await session.load()
    let data = workingCopy(pages: 3)
    try await session.createWorkingCopy(
      document: data, pageCount: 3, pageSize: InkSize(width: a4.width, height: a4.height))

    let document = try #require(PDFDocument(data: data))
    let view = PDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
    view.document = document
    let coordinator = InkDocumentView.Coordinator(
      session: session, allowsFingerDrawing: true, pageLabel: { "\($0)/\($1)" },
      hint: { $0 == .finger ? "finger" : "pencil" })
    coordinator.start()
    defer { coordinator.stop() }

    // Page 3 shown at half size; the user draws across (100…200, 100) on the page.
    let page3 = try #require(document.page(at: 2))
    let shown = try overlay(coordinator, view, page: page3, width: a4.width / 2)
    #expect(shown.pageIndex == 2)
    #expect(shown.canvas.accessibilityLabel == "3/3")
    #expect(shown.canvas.accessibilityHint == "finger", "this test draws with any input")
    shown.canvas.drawing = PKDrawing(strokes: [
      stroke(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 100))
    ])
    coordinator.canvasViewDrawingDidChange(shown.canvas)
    #expect(session.drawing(page: 2) != nil)
    #expect(session.drawing(page: 0) == nil && session.drawing(page: 1) == nil)

    // Page 3 scrolls away and back (a new overlay, full size): the ink is there.
    coordinator.pdfView(view, willEndDisplayingOverlayView: shown, for: page3)
    let back = try overlay(coordinator, view, page: page3, width: a4.width)
    #expect(back !== shown)
    #expect(back.canvas.drawing.strokes.count == 1)
    #expect(abs(back.canvas.drawing.bounds.midX - 150) < 5, "same spot on the page")
    let page1 = try overlay(coordinator, view, page: try #require(document.page(at: 0)), width: 300)
    #expect(page1.canvas.drawing.strokes.isEmpty, "page 1 has no ink")

    await session.flush()
    #expect(session.saveState == .saved)
    try await expectOnlyPage3HasInk(afterReopening: noteID, in: dependencies)
    #expect(session.lastWrittenPage == 2)
    try await expectErasingUnmarks(noteID, back.canvas, coordinator, in: dependencies)
  }

  /// Erasing the last stroke: the drawing data is not empty, but nothing is left on it.
  private func expectErasingUnmarks(
    _ noteID: UUID, _ canvas: PKCanvasView, _ coordinator: InkDocumentView.Coordinator,
    in dependencies: AppDependencies
  ) async throws {
    let session = dependencies.inkSession(for: noteID)
    #expect(dependencies.inkMarks.noteIDs == [noteID], "marked in the library")
    canvas.drawing = PKDrawing()
    coordinator.canvasViewDrawingDidChange(canvas)
    await session.flush()
    #expect(session.lastWrittenPage == nil)
    #expect(dependencies.inkMarks.noteIDs.isEmpty)
  }

  @Test("Undo after the page scrolled away changes the page on screen, not a canvas that is gone")
  func undoAfterScrollingAway() async throws {
    let data = workingCopy(pages: 2)
    let session = try await openSession(workingCopy: data)
    let document = try #require(PDFDocument(data: data))
    let page = try #require(document.page(at: 0))
    let view = PDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
    view.document = document
    let coordinator = InkDocumentView.Coordinator(
      session: session, allowsFingerDrawing: true, pageLabel: { "\($0)/\($1)" }, hint: { _ in "" })
    coordinator.start()
    defer { coordinator.stop() }
    let first = stroke(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 100))
    let second = stroke(from: CGPoint(x: 100, y: 180), to: CGPoint(x: 200, y: 180))

    // Written on, scrolled away and back at another size, written on again.
    let old = try overlay(coordinator, view, page: page, width: a4.width / 2)
    let undoManager = try #require(old.canvas.undoManager)
    #expect(!undoManager.canUndo)
    old.canvas.drawing = PKDrawing(strokes: [first])
    coordinator.canvasViewDrawingDidChange(old.canvas)
    #expect(undoManager.canUndo)
    coordinator.pdfView(view, willEndDisplayingOverlayView: old, for: page)
    let shown = try overlay(coordinator, view, page: page, width: a4.width)
    shown.canvas.drawing = PKDrawing(strokes: shown.canvas.drawing.strokes + [second])
    coordinator.canvasViewDrawingDidChange(shown.canvas)
    #expect(try strokes(in: session) == 2)

    // The system's undo (tool picker, three fingers) asks the canvas on screen.
    let current = try #require(shown.canvas.undoManager)
    current.undo()
    #expect(shown.canvas.drawing.strokes.count == 1)
    #expect(abs(shown.canvas.drawing.bounds.midX - 150) < 5, "the first stroke")
    #expect(try strokes(in: session) == 1)
    current.undo()
    #expect(shown.canvas.drawing.strokes.isEmpty)
    #expect(try strokes(in: session) == 0)
    #expect(!current.canUndo && current.canRedo)

    // Off screen: the drawing changes all the same.
    coordinator.pdfView(view, willEndDisplayingOverlayView: shown, for: page)
    current.redo()
    #expect(try strokes(in: session) == 1)

    // Another window wrote on the page: its writing is not undone from here.
    session.update(
      page: 0, drawing: PKDrawing(strokes: [first, second]).dataRepresentation(), from: UUID())
    #expect(!current.canUndo && !current.canRedo)
    #expect(try strokes(in: session) == 2)
  }

  private func openSession(workingCopy data: Data) async throws -> InkSession {
    let note = NoteSummary(title: "Ink", source: .paste, byteSize: 1)
    let session = AppDependencies.inMemory([note]).inkSession(for: note.id)
    await session.load()
    try await session.createWorkingCopy(
      document: data, pageCount: 2, pageSize: InkSize(width: a4.width, height: a4.height))
    return session
  }

  /// Strokes on page 1, as the session holds them.
  private func strokes(in session: InkSession) throws -> Int {
    try session.drawing(page: 0).map { try PKDrawing(data: $0).strokes.count } ?? 0
  }

  @Test("The library marks written notes after a relaunch, and only those")
  func marksAreReadFromDisk() async throws {
    let dependencies = AppDependencies.inMemory()
    let written = UUID()
    let onlyOpened = UUID()
    for id in [written, onlyOpened] {
      let store = InkStore(directory: dependencies.files.inkDirectory(for: id))
      let copy = try await store.openOrCreateWorkingCopy(
        noteID: id, document: workingCopy(pages: 1), pageCount: 1,
        pageSize: InkSize(width: a4.width, height: a4.height))
      guard id == written else { continue }
      let line = stroke(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 100, y: 50))
      try await store.save(
        PKDrawing(strokes: [line]).dataRepresentation(), for: copy.pageID(0), baseRevision: 0)
    }
    await dependencies.loadInkMarks(for: [written, onlyOpened, UUID()])
    #expect(dependencies.inkMarks.noteIDs == [written])
  }

  @Test("Pages that cannot be read are noticed before an empty screen is shown")
  func damagedPages() async throws {
    let session = try await openSession(workingCopy: workingCopy(pages: 2))
    #expect(session.canOpenPages)
    let url = try #require(session.documentURL)
    try Data("damaged".utf8).write(to: url)
    #expect(!session.canOpenPages)
  }

  @Test("The working copy opens on the page asked for, once")
  func opensOnThePage() throws {
    let window = UIWindow(windowScene: try #require(UIWindowScene.connected))
    let view = InkPDFView()
    view.displayMode = .singlePageContinuous
    view.autoScales = true
    view.document = PDFDocument(data: workingCopy(pages: 10))
    view.initialPage = 7
    window.addSubview(view)
    window.isHidden = false
    view.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
    view.layoutIfNeeded()
    let document = try #require(view.document)
    #expect(view.currentPage.map(document.index(for:)) == 7)

    view.go(to: try #require(document.page(at: 1)))
    view.setNeedsLayout()
    view.layoutIfNeeded()
    #expect(view.currentPage.map(document.index(for:)) == 1, "later layouts keep the place")
  }

  /// The picker floats over the whole window. It once stayed there after writing ended,
  /// over the library's search field and over the next note.
  @Test("The tool picker leaves with the pages")
  func toolPickerGoesAway() async throws {
    let session = InkSession(
      noteID: UUID(), store: InkStore(directory: .temporaryDirectory.appending(path: "no-ink")))
    let coordinator = InkDocumentView.Coordinator(
      session: session, allowsFingerDrawing: true, pageLabel: { "\($0)/\($1)" }, hint: { _ in "" })
    let window = UIWindow(windowScene: try #require(UIWindowScene.connected))
    let view = InkPDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
    view.pageOverlayViewProvider = coordinator
    view.isInMarkupMode = true
    view.document = PDFDocument(data: workingCopy(pages: 3))
    window.addSubview(view)
    window.makeKeyAndVisible()
    defer { window.isHidden = true }
    coordinator.start()

    let deadline = ContinuousClock.now + .seconds(15)
    while !coordinator.isToolPickerVisible, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    try #require(coordinator.isToolPickerVisible, "writing shows the tools")

    // Over the share sheet they covered its lower part. Pages coming on screen under it
    // leave them hidden too.
    coordinator.isCovered = true
    #expect(!coordinator.isToolPickerVisible)
    view.go(to: try #require(view.document?.page(at: 1)))
    view.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(500))
    #expect(!coordinator.isToolPickerVisible, "hidden while something is over the pages")
    coordinator.isCovered = false
    let back = ContinuousClock.now + .seconds(15)
    while !coordinator.isToolPickerVisible, ContinuousClock.now < back {
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(coordinator.isToolPickerVisible, "back with the page")

    coordinator.stop()
    // A page that comes on screen late must not bring the tools back.
    view.go(to: try #require(view.document?.page(at: 2)))
    view.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(500))
    #expect(!coordinator.isToolPickerVisible)
  }

  /// A new session over the same store, as after closing and reopening the note.
  private func expectOnlyPage3HasInk(
    afterReopening noteID: UUID, in dependencies: AppDependencies
  ) async throws {
    let reopened = InkSession(
      noteID: noteID, store: InkStore(directory: dependencies.files.inkDirectory(for: noteID)))
    await reopened.load()
    #expect(reopened.workingCopy?.pageCount == 3)
    let stored = try PKDrawing(data: try #require(reopened.drawing(page: 2)))
    #expect(stored.strokes.count == 1)
    #expect(abs(stored.bounds.midX - 150) < 5, "stored in page points")
    #expect(reopened.drawing(page: 0) == nil && reopened.drawing(page: 1) == nil)
  }
}
