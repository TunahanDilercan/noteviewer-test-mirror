import PDFKit
import PencilKit
import Testing
import UIKit

@testable import HTMLAIViewer

/// Share with Handwriting: the shared PDF shows the page and the ink at the same spot.
@MainActor
@Suite("Marked PDF")
struct MarkedPDFTests {
  private let pageSize = CGSize(width: 200, height: 300)

  /// A plain white working copy with `count` pages.
  private func workingCopy(pages count: Int) throws -> PDFDocument {
    let rect = CGRect(origin: .zero, size: pageSize)
    let data = UIGraphicsPDFRenderer(bounds: rect).pdfData { context in
      for _ in 0..<count {
        context.beginPage()
        UIColor.white.setFill()
        context.fill(rect)
      }
    }
    return try #require(PDFDocument(data: data))
  }

  /// A thick black line across y = 100 (page points), x 40…160.
  private func lineAcross() -> Data {
    let points = [CGPoint(x: 40, y: 100), CGPoint(x: 160, y: 100)].map {
      PKStrokePoint(
        location: $0, timeOffset: 0, size: CGSize(width: 12, height: 12), opacity: 1,
        force: 1, azimuth: 0, altitude: .pi / 2)
    }
    let stroke = PKStroke(
      ink: PKInk(.pen, color: .black),
      path: PKStrokePath(controlPoints: points, creationDate: .now))
    return PKDrawing(strokes: [stroke]).dataRepresentation()
  }

  /// Brightness (0 = black, 1 = white) of the shared PDF's page at a page point.
  private func brightness(of pdf: Data, page index: Int, at point: CGPoint) throws -> CGFloat {
    let page = try #require(PDFDocument(data: pdf)?.page(at: index))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: pageSize, format: format).image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: pageSize))
      context.cgContext.translateBy(x: 0, y: pageSize.height)
      context.cgContext.scaleBy(x: 1, y: -1)
      page.draw(with: .mediaBox, to: context.cgContext)
    }
    var pixel: [UInt8] = [0, 0, 0, 0]
    let space = CGColorSpaceCreateDeviceRGB()
    let info = CGImageAlphaInfo.premultipliedLast.rawValue
    let cgImage = try #require(image.cgImage)
    pixel.withUnsafeMutableBytes { buffer in
      let context = CGContext(
        data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: space, bitmapInfo: info)
      // Draw so that `point` (top-left origin) lands on the single pixel.
      context?.draw(
        cgImage,
        in: CGRect(
          x: -point.x, y: point.y - pageSize.height + 1, width: pageSize.width,
          height: pageSize.height))
    }
    return CGFloat(Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])) / (3 * 255)
  }

  @Test("Ink lands on the same page point in the shared PDF; the rest stays white")
  func inkIsAtTheSameSpot() throws {
    let pdf = try MarkedPDF.render(document: workingCopy(pages: 1)) { _ in lineAcross() }.get()
    #expect(try brightness(of: pdf, page: 0, at: CGPoint(x: 100, y: 100)) < 0.3)
    #expect(try brightness(of: pdf, page: 0, at: CGPoint(x: 100, y: 200)) > 0.9)
  }

  @Test("Black ink written in dark mode is still black on the shared page")
  func darkModeInkStaysDark() throws {
    var pdf: Data?
    let document = try workingCopy(pages: 1)
    UITraitCollection(userInterfaceStyle: .dark).performAsCurrent {
      pdf = try? MarkedPDF.render(document: document) { _ in lineAcross() }.get()
    }
    #expect(try brightness(of: try #require(pdf), page: 0, at: CGPoint(x: 100, y: 100)) < 0.3)
  }

  @Test("Every page is kept, with ink only where it was written")
  func pagesAreKeptInOrder() throws {
    let pdf = try MarkedPDF.render(document: workingCopy(pages: 3)) {
      $0 == 1 ? lineAcross() : nil
    }.get()
    #expect(PDFDocument(data: pdf)?.pageCount == 3)
    #expect(try brightness(of: pdf, page: 0, at: CGPoint(x: 100, y: 100)) > 0.9)
    #expect(try brightness(of: pdf, page: 1, at: CGPoint(x: 100, y: 100)) < 0.3)
    #expect(try brightness(of: pdf, page: 2, at: CGPoint(x: 100, y: 100)) > 0.9)
  }

  @Test("An empty document gives no PDF (the reader shows its PDF error)")
  func emptyDocumentFails() {
    #expect(MarkedPDF.render(document: PDFDocument()) { _ in nil } == .failure(.noPages))
    #expect(MarkedPDF.render(document: nil) { _ in nil } == .failure(.noPages))
  }

  @Test("Handwriting that cannot be decoded stops sharing and names the page")
  func unreadableInkStopsSharing() throws {
    let result = MarkedPDF.render(document: try workingCopy(pages: 3)) { index in
      index == 2 ? Data("not a drawing".utf8) : lineAcross()
    }
    #expect(result == .failure(.unreadableInk(page: 2)), "never a PDF without that writing")
  }

  @Test("A page that cannot be read stops sharing and names the page")
  func unreadablePageStopsSharing() throws {
    let document = MissingPage(missing: 1)
    for _ in 0..<3 {
      document.insert(try #require(try workingCopy(pages: 1).page(at: 0)), at: document.pageCount)
    }
    let result = MarkedPDF.render(document: document) { _ in lineAcross() }
    #expect(result == .failure(.unreadablePage(1)), "never a PDF that skips a page")
  }

  @Test("The user is told which page failed; nothing generic")
  func errorNamesThePage() {
    let ink = UserFacingError(markedPDF: .failure(.unreadableInk(page: 2)))
    let page = UserFacingError(markedPDF: .failure(.unreadablePage(0)))
    #expect(String(localized: ink.message).contains("3"))
    #expect(String(localized: page.message).contains("1"))
    #expect(String(localized: ink.title) == String(localized: page.title))
  }
}

/// A working copy whose page `missing` cannot be read (as a damaged file would).
private final class MissingPage: PDFDocument {
  private let missing: Int

  init(missing: Int) {
    self.missing = missing
    super.init()
  }

  override func page(at index: Int) -> PDFPage? {
    index == missing ? nil : super.page(at: index)
  }
}
