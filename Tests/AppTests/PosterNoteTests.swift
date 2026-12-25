import Core
import PDFKit
import PencilKit
import Persistence
import Testing
import UIKit
import WebKit

@testable import HTMLAIViewer

/// Poster-size notes: far wider than any screen, read and written on by zooming in and out.
/// Sizes and memory are printed ("POSTER"), because neither WebKit nor PDFKit documents them.
@MainActor
@Suite("Poster-size notes", .serialized)
struct PosterNoteTests {
  private func log(_ text: String) {
    FileHandle.standardOutput.write(Data("POSTER | \(text)\n".utf8))
  }

  private static var peakMegabytes: Int {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return usage.ru_maxrss / 1_048_576
  }

  private static func poster(viewport: String?, width: Int = 3000, height: Int = 4000) -> String {
    let meta = viewport.map { "<meta name=\"viewport\" content=\"\($0)\">" } ?? ""
    return """
      <!DOCTYPE html><html><head>\(meta)<style>
      body { margin: 0; width: \(width)px; height: \(height)px; position: relative;
        background: #eef6f0; font: 32px sans-serif }
      div { position: absolute; width: 300px; height: 300px; background: #ff0000 }
      </style></head><body>
      <h1 style="margin: 0; font-size: 160px">Circulation</h1>
      <div style="left: 0; top: 400px">first corner</div>
      <div style="left: \(width - 300)px; top: \(height - 300)px">last corner</div>
      </body></html>
      """
  }

  private static func page(_ size: CGSize) -> Data {
    UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData {
      $0.beginPage()
      UIColor.black.setStroke()
      $0.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 100, dy: 100))
    }
  }

  private func open(
    _ html: String, style: UIUserInterfaceStyle = .light
  ) async throws -> (reader: HostedReader, webView: WKWebView) {
    let reader = try await HostedReader(html: html, style: style)
    let limit = ContinuousClock.now + .seconds(20)
    while !reader.events.contains(.loaded), ContinuousClock.now < limit {
      try await Task.sleep(for: .milliseconds(50))
    }
    try await Task.sleep(for: .seconds(1))
    return (reader, try #require(reader.webView))
  }

  @Test(
    "The reader shows all of a poster and zooms in on it",
    arguments: [nil, "width=device-width, initial-scale=1", "width=3000", "width=device-width"]
      as [String?])
  func livePage(viewport: String?) async throws {
    let (reader, webView) = try await open(Self.poster(viewport: viewport))
    defer { reader.close() }
    let scroll = webView.scrollView
    log(
      "live \(viewport ?? "none") | view \(webView.bounds.size) | content \(scroll.contentSize) "
        + "| zoom \(scroll.zoomScale) from \(scroll.minimumZoomScale) to "
        + "\(scroll.maximumZoomScale)")
    let whole = webView.bounds.width / 3000
    #expect(abs(scroll.zoomScale - whole) < whole * 0.05, "opens with its whole width")
    #expect(scroll.minimumZoomScale <= whole * 1.05, "can be zoomed out again")
    #expect(scroll.maximumZoomScale >= 2, "small print can be read")
  }

  @Test("A poster becomes one page of its own size, with everything on it", arguments: [1.0, 2.0])
  func onePage(zoom: Double) async throws {
    let (reader, webView) = try await open(Self.poster(viewport: nil))
    defer { reader.close() }
    if zoom > 1 { webView.scrollView.setZoomScale(zoom, animated: false) }
    try await Task.sleep(for: .milliseconds(500))
    let data = try #require(await reader.controller.pagedPDF())
    let document = try #require(PDFDocument(data: data))
    let page = try #require(document.page(at: 0))
    log("one page x\(zoom) | pages \(document.pageCount) | \(page.bounds(for: .mediaBox).size)")
    #expect(document.pageCount == 1)
    #expect(page.bounds(for: .mediaBox).size == CGSize(width: 3000, height: 4000))
    #expect(page.string?.contains("last corner") == true, "its words stay text")
    let red = try PagePixels(page).columns(with: PagePixels.red)
    #expect(abs(red - 600) < 20, "both corners are drawn: \(red)")
  }

  @Test("A poster that follows dark mode is light where it is written on")
  func darkMode() async throws {
    let html = Self.poster(viewport: nil).replacing(
      "</style>",
      with: "@media (prefers-color-scheme: dark) { body { background: #101010 } }</style>")
    let (reader, webView) = try await open(html, style: .dark)
    defer { reader.close() }
    let dark = "matchMedia('(prefers-color-scheme: dark)').matches"
    #expect(try await webView.answer(to: dark) == "1")
    let data = try #require(await reader.controller.pagedPDF())
    let page = try #require(PDFDocument(data: data)?.page(at: 0))
    #expect(try PagePixels(page).rows(with: PagePixels.dark) < 400, "only the words are dark")
    try await Task.sleep(for: .milliseconds(300))
    #expect(try await webView.answer(to: dark) == "1", "the live page is dark again")
  }

  @Test("An ordinary note with a wide table keeps its readable size and its sheets")
  func wideTable() async throws {
    let cells = (1...30).map { "<td>Column \($0)</td>" }.joined()
    let words = String(repeating: "<p>A paragraph of an ordinary note.</p>", count: 40)
    let (reader, webView) = try await open(
      "<!DOCTYPE html><html><body>\(words)<table style=\"width:2400px\"><tr>\(cells)</tr></table>"
        + "</body></html>")
    defer { reader.close() }
    #expect(webView.scrollView.zoomScale == 1)
    let data = try #require(await reader.controller.pagedPDF(paper: .a4))
    let size = PDFDocument(data: data)?.page(at: 0)?.bounds(for: .mediaBox).size
    #expect(abs((size?.width ?? 0) - 595.2) < 1)
  }

  private struct Stage {
    let window: UIWindow
    let view: InkPDFView
    let coordinator: InkDocumentView.Coordinator
    let overlay: InkPageOverlay

    @MainActor func end() {
      coordinator.stop()
      window.isHidden = true
    }
  }

  private func makeStage() async throws -> Stage {
    let data = Self.page(CGSize(width: 3000, height: 4000))
    let note = NoteSummary(title: "Poster", source: .paste, byteSize: 1)
    let session = AppDependencies.inMemory([note]).inkSession(for: note.id)
    await session.load()
    try await session.createWorkingCopy(
      document: data, pageCount: 1, pageSize: InkSize(width: 3000, height: 4000))
    let coordinator = InkDocumentView.Coordinator(
      session: session, allowsFingerDrawing: true, pageLabel: { "\($0)/\($1)" }, hint: { _ in "" })
    let window = UIWindow(windowScene: try #require(UIWindowScene.connected))
    let view = InkPDFView(frame: window.bounds)
    view.displayMode = .singlePageContinuous
    view.autoScales = true
    view.pageOverlayViewProvider = coordinator
    view.isInMarkupMode = true
    view.document = PDFDocument(data: data)
    window.addSubview(view)
    window.makeKeyAndVisible()
    coordinator.start()
    let deadline = ContinuousClock.now + .seconds(15)
    while coordinator.shownOverlay(page: 0)?.window == nil, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    let overlay = try #require(coordinator.shownOverlay(page: 0))
    return Stage(window: window, view: view, coordinator: coordinator, overlay: overlay)
  }

  private func line(_ start: CGPoint, _ end: CGPoint) -> PKStroke {
    let points = [start, end].map {
      PKStrokePoint(
        location: $0, timeOffset: 0, size: CGSize(width: 6, height: 6), opacity: 1, force: 1,
        azimuth: 0, altitude: .pi / 2)
    }
    return PKStroke(
      ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: points, creationDate: .now))
  }

  @Test("Writing on a poster: zoomed in, zoomed out to all of it, within memory")
  func writingPage() async throws {
    let stage = try await makeStage()
    defer { stage.end() }
    let view = stage.view
    try await Task.sleep(for: .milliseconds(700))
    let before = Self.peakMegabytes
    let strokes = (0..<300).map { index in
      let start = CGPoint(x: 120 + Double(index % 20) * 140, y: 150 + Double(index / 20) * 250)
      return line(start, CGPoint(x: start.x + 90, y: start.y + 120))
    }
    stage.overlay.canvas.drawing = PKDrawing(strokes: strokes)
    let fit = view.scaleFactorForSizeToFit
    #expect(view.minScaleFactor * 4000 <= view.bounds.height, "all of it can be seen")
    #expect(view.maxScaleFactor >= InkPDFView.closestScale * 0.99, "small print can be written on")
    for scale in [fit, 1, InkPDFView.closestScale, view.minScaleFactor] {
      view.scaleFactor = scale
      try await Task.sleep(for: .milliseconds(900))
      let canvas = stage.overlay.canvas
      log(
        "page | view \(view.bounds.size) asked \(scale) is \(view.scaleFactor) | canvas zoom "
          + "\(canvas.zoomScale) size \(canvas.bounds.size) | peak \(Self.peakMegabytes) MB")
      #expect(abs(view.scaleFactor - scale) < scale * 0.02)
      #expect(canvas.bounds.width * canvas.bounds.height <= InkPageOverlay.largestCanvas * 1.01)
      let page = try #require(view.document?.page(at: 0))
      let onPage = view.convert(CGPoint(x: 2000, y: 4000 - 3000), from: page)
      let zoom = canvas.zoomScale
      let onInk = canvas.convert(CGPoint(x: 2000 * zoom, y: 3000 * zoom), to: view)
      #expect(hypot(onPage.x - onInk.x, onPage.y - onInk.y) < 2, "ink stays on its place")
    }
    #expect(Self.peakMegabytes - before < 400, "\(before) MB before")
  }

  @Test("The shared PDF has the ink of every corner of the poster")
  func markedPoster() throws {
    let corners = [CGPoint(x: 200, y: 200), CGPoint(x: 2700, y: 3700), CGPoint(x: 800, y: 830)]
    let ink = PKDrawing(strokes: corners.map { line($0, CGPoint(x: $0.x + 100, y: $0.y + 40)) })
    let document = PDFDocument(data: Self.page(CGSize(width: 3000, height: 4000)))
    let before = Self.peakMegabytes
    let pdf = try MarkedPDF.render(document: document) { _ in ink.dataRepresentation() }.get()
    log("marked | \(pdf.count) bytes | peak \(before) -> \(Self.peakMegabytes) MB")
    let page = try #require(PDFDocument(data: pdf)?.page(at: 0))
    #expect(page.bounds(for: .mediaBox).size == CGSize(width: 3000, height: 4000))
    let blue = try PagePixels(page).columns { $0 < 130 && $2 > 170 }
    #expect(abs(blue - 300) < 40, "three lines of 100 points: \(blue)")
  }
}
