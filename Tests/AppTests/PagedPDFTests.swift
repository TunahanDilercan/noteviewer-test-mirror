import Core
import CoreGraphics
import Foundation
import PDFKit
import ReaderKit
import Testing
import UIKit
import WebKit

/// Runs inside the app (hosted tests): in a bare package test process WebKit never
/// loads a page, so this check lived in the wrong target before (CI run 47126874587).
@MainActor
@Suite("Paged PDF in the app")
struct PagedPDFTests {
  @Test("A long note becomes several A4 pages")
  func longNoteHasSeveralPages() async throws {
    let paragraphs = (1...120).map { "<p>Paragraph \($0) of a long study note.</p>" }
    let html = "<!DOCTYPE html><html><body>\(paragraphs.joined())</body></html>"
    let data = try await pagedPDF(html)
    let document = try #require(
      CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init), "not a PDF")
    #expect(
      document.numberOfPages > 1, "pages: \(document.numberOfPages), bytes: \(data.count)")
  }

  /// docs/15 step 1: a diagram that reaches the page break is not cut in two in the
  /// working copy (or the exported PDF). The red block starts about 700 pt down, so it
  /// straddles the A4 break; the plain `div` shows the test can see a cut at all.
  @Test(
    "A diagram at the page break moves whole to the next page",
    arguments: [
      ("plain div (control)", #"<div class="box"></div>"#, true),
      ("figure", #"<figure style="margin:0"><div class="box"></div></figure>"#, false),
      ("svg", Self.redSquareSVG, false),
    ])
  func diagramIsNotCut(name: String, diagram: String, expectCut: Bool) async throws {
    let html = """
      <!DOCTYPE html><html><head><style>
      body { margin: 0 }
      .spacer { height: 700px }
      .box { height: 300px; background: #ff0000;
        -webkit-print-color-adjust: exact; print-color-adjust: exact }
      </style></head><body><div class="spacer"></div>\(diagram)</body></html>
      """
    // The render copy the reader loads, with the sandbox prefix and its print rule.
    let pdf = try await pagedPDF(SandboxPreparer.prepare(html))
    let document = try #require(PDFDocument(data: pdf))
    let first = try redRows(in: try #require(document.page(at: 0)))
    let second = try redRows(in: try #require(document.page(at: 1)))
    #expect(second > 0, "\(name): the diagram is on page 2")
    if expectCut {
      #expect(first > 0, "\(name): a plain block is cut (else the layout missed the break)")
    } else {
      #expect(first == 0, "\(name): \(first) red rows left on page 1")
    }
  }

  /// The pages a student writes on: a heading alone at the bottom of one, or a question
  /// apart from its answers, would be hard to work with. The text is read back from the
  /// PDF letter by letter, so this also shows that it can be searched and copied, in
  /// every language of the app.
  @Test(
    "The sample keeps headings with their text and questions with their answers",
    arguments: Self.sampleLanguages)
  func sampleBreaksBetweenSections(language: String) async throws {
    struct Question: Decodable {
      let q: String
      let options: [String]
    }
    let url = try #require(
      Bundle.main.url(forResource: "sample-note-\(language)", withExtension: "html"))
    let html = try String(contentsOf: url, encoding: .utf8)
    let json = try #require(html.firstMatch(of: /var QUESTIONS = (.+);\n/)).1
    let questions = try JSONDecoder().decode([Question].self, from: Data(json.utf8))
    let quiz = try #require(html.firstMatch(of: /<h2 id="quiz">(.+?)<\/h2>/)).1

    let pdf = try await pagedPDF(SandboxPreparer.prepare(html))
    let document = try #require(PDFDocument(data: pdf))
    let pages = (0..<document.pageCount).map { plain(document.page(at: $0)?.string ?? "") }
    func together(_ texts: [String]) -> Bool {
      pages.contains { page in texts.allSatisfy { page.contains(plain($0)) } }
    }

    for match in html.matches(of: /<h2>(.+?)<\/h2>\s*<p>(.+?)<\/p>/) {
      #expect(together([String(match.1), String(match.2)]), "\(match.1): \(pages)")
    }
    #expect(together([String(quiz), questions[0].q]), "the quiz heading and its first question")
    for question in questions {
      #expect(together([question.q] + question.options), "\(question.q): \(pages)")
    }
  }

  @Test("The samples of all languages are in the app, so the test above runs for each")
  func samplesAreBundled() {
    #expect(Set(["en", "de", "tr"]).isSubset(of: Self.sampleLanguages))
  }

  /// The system font has letters of its own for some languages, and a PDF must still name
  /// them (`SandboxPreparer.printRule`).
  @Test(
    "Turkish letters in a PDF can be searched and copied",
    arguments: [
      (#"<html lang="tr"><body>"#, "</body>"),
      (#"<html lang="en"><body><div lang="tr">"#, "</div></body>"),
    ])
  func turkishLetters(start: String, end: String) async throws {
    let html = """
      <!DOCTYPE html>\(start)<p>bir iki <b>bilgi</b> \u{131}\u{15F}\u{131}k \u{130}zmir</p>
      <p style="text-transform:uppercase">istanbul \u{131}rmak</p>\(end)</html>
      """
    let pdf = try await pagedPDF(SandboxPreparer.prepare(html))
    let page = plain(PDFDocument(data: pdf)?.page(at: 0)?.string ?? "")
    #expect(page.contains(plain("bir iki bilgi \u{131}\u{15F}\u{131}k \u{130}zmir")), "\(page)")
    #expect(page.contains(plain("\u{130}STANBUL IRMAK")), "\(page)")
  }

  // MARK: - Helpers

  private nonisolated static let sampleLanguages: [String] =
    (Bundle.main.urls(forResourcesWithExtension: "html", subdirectory: nil) ?? [])
    .map { $0.deletingPathExtension().lastPathComponent }
    .filter { $0.hasPrefix("sample-note-") }
    .map { String($0.dropFirst("sample-note-".count)) }
    .sorted()

  /// Text without spaces, line breaks and HTML escapes, to compare a page with its source.
  private func plain(_ text: String) -> String {
    text.replacing("&#x27;", with: "'").replacing("&quot;", with: "\"").replacing(
      "&amp;", with: "&"
    )
    .precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
  }

  private nonisolated static let redSquareSVG =
    #"<svg width="300" height="300" style="display:block">"#
    + ##"<rect width="300" height="300" fill="#ff0000"/></svg>"##

  private func pagedPDF(_ html: String) async throws -> Data {
    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    window.addSubview(webView)
    window.isHidden = false
    defer { window.isHidden = true }
    webView.loadHTMLString(html, baseURL: nil)
    try await waitUntilLoaded(webView)

    let controller = ReaderController()
    controller.attach(webView)
    return try #require(await controller.pagedPDF(paper: .a4), "no page was drawn")
  }

  private func waitUntilLoaded(_ webView: WKWebView) async throws {
    for _ in 0..<150 {
      if !webView.isLoading, webView.estimatedProgress >= 1 {
        // One more moment for layout after the load finished.
        try await Task.sleep(for: .milliseconds(300))
        return
      }
      try await Task.sleep(for: .milliseconds(100))
    }
    Issue.record("web view did not finish loading")
  }

  /// Rows of the page (1 px per point) that contain clearly red pixels.
  private func redRows(in page: PDFPage) throws -> Int {
    let size = page.bounds(for: .mediaBox).size
    let width = Int(size.width)
    let height = Int(size.height)
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.setFillColor(UIColor.white.cgColor)
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      page.draw(with: .mediaBox, to: context)
      return true
    }
    try #require(drawn, "bitmap context")
    var rows = 0
    for row in 0..<height {
      let start = row * width * 4
      for column in stride(from: 0, to: width * 4, by: 4) {
        let red = pixels[start + column]
        let green = pixels[start + column + 1]
        let blue = pixels[start + column + 2]
        if red > 200, green < 80, blue < 80 {
          rows += 1
          break
        }
      }
    }
    return rows
  }
}
