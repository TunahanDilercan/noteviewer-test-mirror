import PDFKit
import PencilKit
import UIKit

/// Why a PDF with handwriting was not made. Nothing is shared then: an incomplete PDF
/// would look like the whole note, and the recipient would miss pages or writing.
enum MarkedPDFError: Error, Equatable {
  /// No working copy on screen, or it has no pages.
  case noPages
  /// A page of the working copy could not be read (0-based index).
  case unreadablePage(Int)
  /// The handwriting stored for a page could not be decoded (0-based index). It is not
  /// deleted; it is just not drawn.
  case unreadableInk(page: Int)
  /// The finished PDF does not have every page.
  case incomplete
}

/// The working copy with the user's handwriting drawn onto each page, as one standard
/// PDF that any viewer shows (docs/15 step 4). Built only when sharing: nothing is
/// stored, and the editable ink stays separate from it. Every page and every drawing
/// is checked first; the PDF is all of them or nothing.
@MainActor
enum MarkedPDF {
  /// Ink image resolution: 3 pixels per page point (about 216 dpi).
  static let inkScale: CGFloat = 3
  /// Ink is drawn in squares of this many points, each about 26 MB: the ink of a whole
  /// poster in one picture would take hundreds.
  static let tileSide: CGFloat = 850

  /// - Parameter drawing: a page's ink in page points (what the user sees, saved or
  ///   not), or nil when the page has none.
  static func render(
    document: PDFDocument?, drawing: (Int) -> Data?
  ) -> Result<Data, MarkedPDFError> {
    guard let document, document.pageCount > 0 else { return .failure(.noPages) }
    var pages: [(page: PDFPage, ink: PKDrawing?)] = []
    for index in 0..<document.pageCount {
      guard let page = document.page(at: index) else { return .failure(.unreadablePage(index)) }
      var ink: PKDrawing?
      if let stored = drawing(index) {
        guard let decoded = try? PKDrawing(data: stored) else {
          return .failure(.unreadableInk(page: index))
        }
        ink = decoded.strokes.isEmpty ? nil : decoded
      }
      pages.append((page, ink))
    }
    let data = UIGraphicsPDFRenderer(bounds: .zero).pdfData { context in
      for (page, ink) in pages {
        autoreleasepool {
          let rect = CGRect(origin: .zero, size: page.bounds(for: .mediaBox).size)
          context.beginPage(withBounds: rect, pageInfo: [:])
          drawPage(page, height: rect.height, in: context.cgContext)
          if let ink { draw(ink, on: rect) }
        }
      }
    }
    guard PDFDocument(data: data)?.pageCount == pages.count else { return .failure(.incomplete) }
    return .success(data)
  }

  /// PDF pages draw bottom-up; the renderer's context is top-down like the ink.
  private static func drawPage(_ page: PDFPage, height: CGFloat, in context: CGContext) {
    context.saveGState()
    context.translateBy(x: 0, y: height)
    context.scaleBy(x: 1, y: -1)
    page.draw(with: .mediaBox, to: context)
    context.restoreGState()
  }

  /// Squares without ink are left out.
  private static func draw(_ ink: PKDrawing, on page: CGRect) {
    for top in stride(from: 0, to: page.height, by: tileSide) {
      for left in stride(from: 0, to: page.width, by: tileSide) {
        let tile = CGRect(x: left, y: top, width: tileSide, height: tileSide).intersection(page)
        guard ink.strokes.contains(where: { $0.renderBounds.intersects(tile) }) else { continue }
        // Each picture is freed before the next.
        autoreleasepool { inkImage(ink, in: tile).draw(in: tile) }
      }
    }
  }

  /// Shared pages are white paper: the ink is rendered as in light mode, otherwise
  /// black ink written in dark mode would come out white.
  private static func inkImage(_ ink: PKDrawing, in rect: CGRect) -> UIImage {
    var image = UIImage()
    UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
      image = ink.image(from: rect, scale: inkScale)
    }
    return image
  }
}
