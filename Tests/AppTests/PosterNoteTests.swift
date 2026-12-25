import Core
import PDFKit
import PencilKit
import Persistence
import Testing
import UIKit
import WebKit

@testable import HTMLAIViewer

/// Poster-size notes: far wider than any screen, read and written on by zooming in and out.
/// What WebKit and PDFKit do with them is printed ("POSTER"), because neither documents it.
@MainActor
@Suite("Poster-size notes", .serialized)
struct PosterNoteTests {
  private func log(_ text: String) {
    FileHandle.standardOutput.write(Data("POSTER | \(text)\n".utf8))
  }

  private var peakMemory: String {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return "\(usage.ru_maxrss / 1_048_576) MB"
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

  @Test(
    "The live page",
    arguments: [nil, "width=device-width, initial-scale=1", "width=3000", "width=device-width"]
      as [String?])
  func livePage(viewport: String?) async throws {
    let reader = try await HostedReader(html: Self.poster(viewport: viewport))
    defer { reader.close() }
    let limit = ContinuousClock.now + .seconds(20)
    while !reader.events.contains(.loaded), ContinuousClock.now < limit {
      try await Task.sleep(for: .milliseconds(50))
    }
    let webView = try #require(reader.webView)
    try await Task.sleep(for: .milliseconds(700))
    let scroll = webView.scrollView
    let inner = try await webView.answer(
      to: "[innerWidth, document.documentElement.scrollWidth, "
        + "document.documentElement.scrollHeight].join()")
    log(
      "live \(viewport ?? "none") | view \(webView.bounds.size) | content \(scroll.contentSize) "
        + "| zoom \(scroll.zoomScale) from \(scroll.minimumZoomScale) to "
        + "\(scroll.maximumZoomScale) | inner, scroll width, height \(inner)")

    let whole = try await webView.pdf(configuration: WKPDFConfiguration())
    let page = PDFDocument(data: whole)
    log(
      "one page \(viewport ?? "none") | \(whole.count) bytes | pages \(page?.pageCount ?? 0) | "
        + "\(page?.page(at: 0)?.bounds(for: .mediaBox).size ?? .zero) | text "
        + "\((page?.string ?? "").replacing("\n", with: " "))")
    let sheets = await reader.controller.pagedPDF()
    let paged = sheets.flatMap { PDFDocument(data: $0) }
    log(
      "on sheets \(viewport ?? "none") | pages \(paged?.pageCount ?? 0) | text "
        + "\((paged?.string ?? "").replacing("\n", with: " "))")
  }

  @Test("Writing on one page of 3000 x 4000 points")
  func writingPage() async throws {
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
    defer {
      coordinator.stop()
      window.isHidden = true
    }
    let deadline = ContinuousClock.now + .seconds(15)
    while coordinator.shownOverlay(page: 0)?.window == nil, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    let overlay = try #require(coordinator.shownOverlay(page: 0))
    let fit = view.scaleFactorForSizeToFit
    view.maxScaleFactor = fit * 20
    for zoom in [1, 2, 5, 10, 15] as [CGFloat] {
      view.scaleFactor = fit * zoom
      try await Task.sleep(for: .milliseconds(900))
      let canvas = overlay.canvas
      log(
        "page x\(zoom) | view \(view.bounds.size) scale \(view.scaleFactor) | overlay "
          + "\(overlay.bounds.size) | canvas zoom \(canvas.zoomScale) size \(canvas.bounds.size) "
          + "| peak \(peakMemory)")
    }
  }
}
