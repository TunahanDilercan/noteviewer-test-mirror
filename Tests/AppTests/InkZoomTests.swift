import Core
import PDFKit
import PencilKit
import Persistence
import Testing
import UIKit

@testable import HTMLAIViewer

/// Zooming, turning and scrolling the real PDF view with canvases on its pages. What the
/// view did is printed ("INK"), because PDFKit's documentation does not say how it sizes an
/// overlay while the page is zoomed.
@MainActor
@Suite("Ink while zooming", .serialized)
struct InkZoomTests {
  private let a4 = CGSize(width: 595.2, height: 841.8)

  private func log(_ text: String) {
    FileHandle.standardOutput.write(Data("INK | \(text)\n".utf8))
  }

  /// The most memory the test app has used so far.
  private var peakMemory: String {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return "\(usage.ru_maxrss / 1_048_576) MB"
  }

  private func line(from start: CGPoint, to end: CGPoint) -> PKStroke {
    let points = [start, end].map {
      PKStrokePoint(
        location: $0, timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1,
        azimuth: 0, altitude: .pi / 2)
    }
    return PKStroke(
      ink: PKInk(.pen, color: .red), path: PKStrokePath(controlPoints: points, creationDate: .now))
  }

  private struct Stage {
    let window: UIWindow
    let view: InkPDFView
    let coordinator: InkDocumentView.Coordinator
    let session: InkSession

    @MainActor func end() {
      coordinator.stop()
      window.isHidden = true
    }
  }

  private func makeStage(pages: Int, size: CGSize) async throws -> Stage {
    let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: a4)).pdfData { context in
      for _ in 0..<pages {
        context.beginPage()
        UIColor.black.setStroke()
        context.stroke(CGRect(x: 100, y: 100, width: 100, height: 100))
      }
    }
    let note = NoteSummary(title: "Ink", source: .paste, byteSize: 1)
    let session = AppDependencies.inMemory([note]).inkSession(for: note.id)
    await session.load()
    try await session.createWorkingCopy(
      document: data, pageCount: pages, pageSize: InkSize(width: a4.width, height: a4.height))
    let coordinator = InkDocumentView.Coordinator(
      session: session, allowsFingerDrawing: true, pageLabel: { "\($0)/\($1)" }, hint: { _ in "" })
    let window = UIWindow(windowScene: try #require(UIWindowScene.connected))
    let view = InkPDFView(frame: CGRect(origin: .zero, size: size))
    view.displayMode = .singlePageContinuous
    view.autoScales = true
    view.pageOverlayViewProvider = coordinator
    view.isInMarkupMode = true
    view.document = PDFDocument(data: data)
    window.addSubview(view)
    window.makeKeyAndVisible()
    coordinator.start()
    return Stage(window: window, view: view, coordinator: coordinator, session: session)
  }

  private func overlay(_ page: Int, on stage: Stage) async throws -> InkPageOverlay {
    let deadline = ContinuousClock.now + .seconds(15)
    while stage.coordinator.shownOverlay(page: page)?.window == nil, ContinuousClock.now < deadline
    {
      try await Task.sleep(for: .milliseconds(50))
    }
    return try #require(stage.coordinator.shownOverlay(page: page))
  }

  /// Longer than the pause after which the ink is drawn anew.
  private func settle() async throws { try await Task.sleep(for: .milliseconds(700)) }

  /// The page point (from the top left) as the PDF view and as the canvas place it.
  private func places(
    of point: CGPoint, _ overlay: InkPageOverlay, _ stage: Stage
  ) throws -> (page: CGPoint, ink: CGPoint) {
    let page = try #require(stage.view.document?.page(at: overlay.pageIndex))
    let onPage = stage.view.convert(CGPoint(x: point.x, y: a4.height - point.y), from: page)
    let zoom = overlay.canvas.zoomScale
    let onCanvas = CGPoint(x: point.x * zoom, y: point.y * zoom)
    return (onPage, overlay.canvas.convert(onCanvas, to: stage.view))
  }

  private func expectInkOnPage(
    _ overlay: InkPageOverlay, _ stage: Stage, _ name: String,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let top = try places(of: CGPoint(x: 100, y: 100), overlay, stage)
    let bottom = try places(of: CGPoint(x: 500, y: 700), overlay, stage)
    let onScreen = (bottom.page.x - top.page.x) / 400
    let canvas = overlay.canvas
    log(
      "\(name) | view scale \(stage.view.scaleFactor) | screen \(onScreen) | overlay bounds "
        + "\(overlay.bounds.size) | canvas zoom \(canvas.zoomScale) size \(canvas.bounds.size) "
        + "content \(canvas.contentSize) offset \(canvas.contentOffset) "
        + "layer scale \(canvas.layer.contentsScale) | peak \(peakMemory)")
    for pair in [top, bottom] {
      #expect(abs(pair.page.x - pair.ink.x) < 1.5, "\(name)", sourceLocation: sourceLocation)
      #expect(abs(pair.page.y - pair.ink.y) < 1.5, "\(name)", sourceLocation: sourceLocation)
    }
    let sharp = min(onScreen, InkPageOverlay.sharpestScale)
    #expect(
      abs(canvas.zoomScale - sharp) < sharp * 0.03, "\(name): drawn at the size it is seen",
      sourceLocation: sourceLocation)
  }

  @Test("Ink stays on its place and sharp at every zoom, and is stored unchanged")
  func zoom() async throws {
    let stage = try await makeStage(pages: 3, size: CGSize(width: 390, height: 700))
    defer { stage.end() }
    let page = try await overlay(0, on: stage)
    try await settle()
    try expectInkOnPage(page, stage, "fitted")
    page.canvas.drawing = PKDrawing(strokes: [
      line(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 200))
    ])
    stage.coordinator.canvasViewDrawingDidChange(page.canvas)
    let written = try #require(stage.session.drawing(page: 0))

    let fit = stage.view.scaleFactor
    for zoom in [2, 4, InkPDFView.closestZoom, 1.5, 1] {
      stage.view.scaleFactor = fit * zoom
      try await settle()
      let shown = try await overlay(0, on: stage)
      try expectInkOnPage(shown, stage, "zoom \(zoom)")
      #expect(shown.canvas.drawing.strokes.count == 1)
    }
    #expect(stage.session.drawing(page: 0) == written, "zooming is no change to save")
  }

  @Test("Turned: a page that filled the width fills it again, a zoomed one stays zoomed")
  func turn() async throws {
    let stage = try await makeStage(pages: 6, size: CGSize(width: 400, height: 800))
    defer { stage.end() }
    let document = try #require(stage.view.document)
    stage.view.go(to: try #require(document.page(at: 3)))
    _ = try await overlay(3, on: stage)
    try await settle()
    let upright = stage.view.scaleFactor

    stage.view.frame = CGRect(x: 0, y: 0, width: 800, height: 400)
    try await settle()
    log("turned | \(upright) -> \(stage.view.scaleFactor) | page \(shownPage(stage))")
    #expect(abs(stage.view.scaleFactor / upright - 2) < 0.15, "fills the new width")
    #expect(shownPage(stage) == 3, "the same page")
    try expectInkOnPage(try await overlay(3, on: stage), stage, "turned")

    stage.view.scaleFactor = stage.view.minScaleFactor * 2
    try await settle()
    stage.view.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
    try await settle()
    let zoom = stage.view.scaleFactor / stage.view.scaleFactorForSizeToFit
    log("zoomed and turned | zoom \(zoom) | page \(shownPage(stage))")
    #expect(abs(zoom - 2) < 0.1, "still twice the width")

    stage.view.scaleFactor = stage.view.minScaleFactor / 3
    #expect(stage.view.scaleFactor >= stage.view.minScaleFactor * 0.99, "never smaller than fitted")
  }

  private func shownPage(_ stage: Stage) -> Int {
    guard let page = stage.view.currentPage, let document = stage.view.document else { return -1 }
    return document.index(for: page)
  }

  /// A page written full: what happens after the pen is lifted must not be felt.
  @Test("One more stroke on a page with two thousand")
  func strokeOnAFullPage() async throws {
    let stage = try await makeStage(pages: 1, size: CGSize(width: 800, height: 1000))
    defer { stage.end() }
    let page = try await overlay(0, on: stage)
    var strokes: [PKStroke] = []
    for index in 0..<2000 {
      let start = CGPoint(x: 20 + Double(index % 50) * 11, y: 20 + Double(index / 50) * 20)
      strokes.append(line(from: start, to: CGPoint(x: start.x + 8, y: start.y + 12)))
    }
    page.show(PKDrawing(strokes: strokes))
    strokes.append(line(from: CGPoint(x: 5, y: 5), to: CGPoint(x: 9, y: 9)))
    page.canvas.drawing = PKDrawing(strokes: strokes)
    let start = ContinuousClock.now
    stage.coordinator.canvasViewDrawingDidChange(page.canvas)
    let time = (ContinuousClock.now - start) / .milliseconds(1)
    log("stroke on a full page | \(time) ms | \(stage.session.drawing(page: 0)?.count ?? 0) bytes")
    #expect(time < 200)
    await stage.session.flush()
    #expect(stage.session.saveState == .saved)
  }
}
