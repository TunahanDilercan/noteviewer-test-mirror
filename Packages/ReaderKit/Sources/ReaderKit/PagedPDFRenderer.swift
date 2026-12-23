import UIKit
import WebKit

/// Paper sizes in PostScript points.
public enum PaperSize: Sendable {
  case a4
  case usLetter

  var size: CGSize {
    switch self {
    case .a4: CGSize(width: 595.2, height: 841.8)
    case .usLetter: CGSize(width: 612, height: 792)
    }
  }

  /// Letter for regions that use the US measurement system, A4 elsewhere.
  public static func preferred(for locale: Locale = .current) -> PaperSize {
    locale.measurementSystem == .us ? .usLetter : .a4
  }
}

/// Renders a web view's content into a multi-page PDF, the way printing would
/// (page breaks, `@media print` styles), instead of one endless page.
@MainActor
enum PagedPDFRenderer {
  /// A page can claim any height, and every sheet is drawn on the main thread. The
  /// longest real note (8 MB of text) stays below this.
  static let maxPages = 3000

  /// Returns nil when the content lays out to more than `maxPages` or zero pages: such a PDF is not empty
  /// data (it still has a header), but there is nothing to share.
  static func render(_ webView: WKWebView, paper: PaperSize, margin: CGFloat = 36) -> Data? {
    let paperRect = CGRect(origin: .zero, size: paper.size)
    let renderer = FixedPageRenderer(
      paperRect: paperRect, printableRect: paperRect.insetBy(dx: margin, dy: margin))
    renderer.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)

    var drawnPages = 0
    let data = UIGraphicsPDFRenderer(bounds: paperRect).pdfData { context in
      var pages = renderer.numberOfPages
      guard (1...maxPages).contains(pages) else { return }
      renderer.prepare(forDrawingPages: NSRange(location: 0, length: pages))
      // The space below the last line can spill over to a sheet with nothing on it.
      while pages > 1, isBlank(page: pages - 1, of: renderer) { pages -= 1 }
      for page in 0..<pages {
        context.beginPage()
        renderer.drawPage(at: page, in: context.pdfContextBounds)
        drawnPages += 1
      }
    }
    return accept(data, pageCount: drawnPages)
  }

  /// Whether a page shows nothing but one colour inside its margins: the white paper, or
  /// the background of the note.
  private static func isBlank(page: Int, of renderer: UIPrintPageRenderer) -> Bool {
    let width = Int(renderer.paperRect.width)
    let height = Int(renderer.paperRect.height)
    var pixels = [UInt32](repeating: 0, count: width * height)
    let drawn = pixels.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      // The paper: a note's own white background must look the same as no background.
      context.setFillColor(UIColor.white.cgColor)
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      UIGraphicsPushContext(context)
      renderer.drawPage(at: page, in: renderer.paperRect)
      UIGraphicsPopContext()
      return true
    }
    guard drawn else { return false }
    // One pixel in from each edge, where a background can be half covered.
    let inside = renderer.printableRect.insetBy(dx: 1, dy: 1)
    let columns = Int(inside.minX.rounded(.up))..<Int(inside.maxX)
    let rows = Int(inside.minY.rounded(.up))..<Int(inside.maxY)
    let first = pixels[rows.lowerBound * width + columns.lowerBound]
    return rows.allSatisfy { row in
      columns.allSatisfy { pixels[row * width + $0] == first }
    }
  }

  /// The export result for a rendered PDF: nil (the reader's PDF error) when no page
  /// was drawn or no bytes came out.
  static func accept(_ data: Data, pageCount: Int) -> Data? {
    pageCount > 0 && !data.isEmpty ? data : nil
  }
}

/// `UIPrintPageRenderer` with a fixed paper and printable area.
private final class FixedPageRenderer: UIPrintPageRenderer {
  private let fixedPaperRect: CGRect
  private let fixedPrintableRect: CGRect

  init(paperRect: CGRect, printableRect: CGRect) {
    fixedPaperRect = paperRect
    fixedPrintableRect = printableRect
    super.init()
  }

  override var paperRect: CGRect { fixedPaperRect }
  override var printableRect: CGRect { fixedPrintableRect }
}
