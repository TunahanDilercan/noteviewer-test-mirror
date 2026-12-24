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
  /// apart from its answers, would be hard to work with. Each text gets a Latin mark, so
  /// this looks at the page breaks in every script.
  @Test(
    "The sample keeps headings with their text and questions with their answers",
    arguments: SampleNote.languages)
  func sampleBreaksBetweenSections(language: String) async throws {
    let sample = try SampleNote(language: language)
    let pdf = try await pagedPDF(SandboxPreparer.prepare(try sample.marked()))
    let document = try #require(PDFDocument(data: pdf))
    // Only the Latin letters: in Hindi and Marathi a vowel sign of the next line can land
    // inside a mark when the text is read back.
    let pages = (0..<document.pageCount).map { index in
      (document.page(at: index)?.string ?? "").filter { $0.isASCII && $0.isLetter }
    }
    for group in sample.marks {
      #expect(
        pages.contains { page in group.allSatisfy(page.contains) }, "\(group): \(pages)")
    }
    let last = try #require(pages.last)
    #expect(!last.isEmpty, "no empty sheet at the end of \(pages.count)")
  }

  /// What a student searches or copies in the exported PDF. In the scripts below a letter
  /// has several shapes or changes its place, and PDF text does not promise its order.
  @Test("The sample can be read back from the PDF", arguments: SampleNote.languages)
  func sampleTextIsReadable(language: String) async throws {
    let sample = try SampleNote(language: language)
    let pdf = try await pagedPDF(SandboxPreparer.prepare(sample.html))
    let document = try #require(PDFDocument(data: pdf))
    let text = plain((0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined())
    let missing = try sample.texts.filter { !text.contains(plain($0)) }
    if Self.shapedScripts.contains(language) {
      withKnownIssue("\(language): shaped scripts", isIntermittent: true) {
        #expect(missing.isEmpty, "\(text)")
      }
    } else {
      #expect(missing.isEmpty, "\(text)")
    }
  }

  /// Measures how a PDF can name the Armenian question sign, which stands over a letter:
  /// "\u{53B}\u{55E}" comes back as one unknown sign. Prints what each rule gives.
  @Test(
    "Armenian question words in a PDF",
    arguments: [
      "", "-webkit-locale:auto", "font-variant-ligatures:none", "font-kerning:none",
      "text-rendering:optimizeSpeed", "letter-spacing:0.01px",
      #"font-feature-settings:"liga" 0,"clig" 0,"calt" 0,"rlig" 0"#,
      #"font-feature-settings:"ccmp" 0"#, #"font-feature-settings:"mark" 0"#,
      "font-family:Mshtakan", #"font-family:"Noto Sans Armenian""#, "font-family:Helvetica",
    ])
  func armenianQuestionWords(rule: String) async throws {
    let words = "\u{53B}\u{55E}\u{576}\u{579}\u{576} \u{578}\u{55E}\u{580}\u{576}"
    let html = """
      <!DOCTYPE html><html lang="hy"><head><style>body{font-family:-apple-system}p{\(rule)}
      </style></head><body><p>\(words)</p></body></html>
      """
    let pdf = try await pagedPDF(SandboxPreparer.prepare(html))
    let page = plain(PDFDocument(data: pdf)?.page(at: 0)?.string ?? "")
    withKnownIssue("measured, not decided", isIntermittent: true) {
      #expect(page.contains(plain(words)), "rule '\(rule)' gives \(page)")
    }
  }

  @Test("The samples of all languages are in the app, so the tests above run for each")
  func samplesAreBundled() {
    #expect(Set(["en", "de", "tr"]).isSubset(of: SampleNote.languages))
  }

  @Test(
    "A short note is one page, and the space below a long one adds no empty sheet",
    arguments: ["", ";background:#fff", ";background:#fdf6e3"])
  func noEmptySheetAtTheEnd(background: String) async throws {
    func pages(_ html: String) async throws -> Int {
      try #require(PDFDocument(data: try await pagedPDF(html))).pageCount
    }
    let start = "<!DOCTYPE html><html><body style=\"margin:0\(background)\"><p>Text</p>"
    #expect(try await pages(start + "</body></html>") == 1)
    #expect(
      try await pages(start + "<div style=\"height:900px\"></div></body></html>") == 1)
    #expect(
      try await pages(start + "<div style=\"height:900px\"></div><p>End</p></body></html>") == 2)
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

  private static let shapedScripts: Set<String> = [
    "ar", "ur", "fa", "hi", "mr", "ne", "bn", "gu", "pa", "or", "ta", "te", "kn", "ml",
    "si", "th", "lo", "km", "my", "hy",
  ]

  /// Text without spaces, line breaks and HTML escapes, to compare a page with its source.
  /// The system font draws some letters of two alphabets with one shape, and the PDF names
  /// only one of them: Cyrillic "\u{43A}" comes back as "\u{138}", Vietnamese "\u{110}" as
  /// "\u{D0}", Azerbaijani "\u{259}" as "\u{1DD}", Kazakh "\u{4D9}" as Latin "\u{259}".
  /// The page looks right.
  private func plain(_ text: String) -> String {
    let shared: [Character: Character] = [
      "\u{138}": "\u{43A}", "\u{1A9}": "\u{3A3}", "\u{2EDB}": "\u{98CE}",
      "\u{D0}": "\u{110}", "\u{1DD}": "\u{259}", "\u{18E}": "\u{18F}",
      "\u{4D9}": "\u{259}", "\u{4D8}": "\u{18F}",
    ]
    return String(
      text.replacing("&#x27;", with: "'").replacing("&quot;", with: "\"")
        .replacing("&amp;", with: "&")
        .precomposedStringWithCompatibilityMapping
        .filter { !$0.isWhitespace }.map { shared[$0] ?? $0 })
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
