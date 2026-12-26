import Core
import Foundation
import PDFKit
import ReaderKit
import Testing
import UIKit
import WebKit

/// Temporary: what a PDF looks like and says on this system, for several print rules.
@MainActor
@Suite("Paper measure")
struct PaperMeasureTests {
  private static let base =
    "svg,img,canvas,video,figure,table,pre,blockquote,h1,h2,h3,h4,h5,h6{break-inside:avoid}"
  private static let locales: [(String, String)] = [
    ("none", ""),
    ("auto", "-webkit-locale:auto"),
    ("tr", "-webkit-locale:\"tr\""),
    ("en", "-webkit-locale:\"en\""),
    ("tur", "-webkit-locale:\"tur\""),
    ("tr-Cyrl", "-webkit-locale:\"tr-Cyrl\""),
    ("tr-Arab", "-webkit-locale:\"tr-Arab\""),
    ("az-Cyrl", "-webkit-locale:\"az-Cyrl\""),
    ("az-Arab", "-webkit-locale:\"az-Arab\""),
    ("tt", "-webkit-locale:\"tt\""),
    ("locl0", "font-feature-settings:\"locl\" 0"),
    ("override", "font-language-override:\"ENG\""),
    ("noliga", "font-variant-ligatures:none"),
    ("auto+locl0", "-webkit-locale:auto;font-feature-settings:\"locl\" 0"),
  ]

  @Test func locale() async throws {
    let words = """
      <p>bir iki <b>bilgi</b> \u{131}\u{15F}\u{131}k \u{130}zmir finans</p>
      <p style="text-transform:uppercase">istanbul \u{131}rmak</p>
      <p style="text-transform:capitalize">istanbul \u{131}rmak</p>
      """
    for (name, rule) in Self.locales {
      for language in ["tr", "az"] {
        let html =
          "<!DOCTYPE html><html lang=\"\(language)\"><body style=\"font:40px system-ui\">\(words)</body></html>"
        let pdf = try await paged(html, rule: "\(Self.base) :lang(tr),:lang(az){\(rule)}")
        let page = try #require(PDFDocument(data: pdf)?.page(at: 0))
        let text = (page.string ?? "").replacingOccurrences(of: "\n", with: " / ")
        print("MEASURE | locale | \(name) | \(language) | \(text)")
        if language == "tr" { attach(page, "locale-\(name).png", height: 330) }
      }
    }
    for (language, sample) in [("bg", "Вода в облаците, къде и защо"), ("sr", "Небо и облаци, баба")] {
      for (name, rule) in Self.locales.prefix(4) {
        let html = "<!DOCTYPE html><html lang=\"\(language)\"><body style=\"font:40px system-ui\"><p>\(sample)</p></body></html>"
        let pdf = try await paged(html, rule: "\(Self.base) :lang(bg),:lang(sr){\(rule)}")
        let text = PDFDocument(data: pdf)?.page(at: 0)?.string ?? ""
        print("MEASURE | locale | \(name) | \(language) | \(text)")
      }
    }
  }

  /// How many sheets each sample takes, and what is on the last one.
  @Test func sheets() async throws {
    let rules = [
      ("now", ""),
      ("footer", "footer{margin-top:1rem;break-inside:avoid}main{padding-bottom:0}"),
      (
        "tight",
        "footer{margin-top:1rem;break-inside:avoid}main{padding-top:0;padding-bottom:0}"
          + ".feedback{min-height:0;margin:0}"
      ),
    ]
    for language in SampleNote.languages {
      let sample = try SampleNote(language: language)
      var line: [String] = []
      for (name, extra) in rules {
        // After the page's own rules, so that they win.
        let html = sample.html.replacing(
          "</head>", with: "<style media=\"print\">\(extra)</style></head>")
        let pdf = try await paged(html, rule: nil)
        let document = try #require(PDFDocument(data: pdf))
        let last = try #require(document.page(at: document.pageCount - 1))
        let text = (last.string ?? "").replacingOccurrences(of: "\n", with: " ")
        line.append("\(name) \(document.pageCount) [\(text.count): \(text.suffix(28))]")
        if ["be", "ja", "en"].contains(language) {
          attach(last, "sheet-\(language)-\(name).png", height: 842)
        }
      }
      print("MEASURE | sheets | \(language) | \(line.joined(separator: " | "))")
    }
  }

  private func attach(_ page: PDFPage, _ name: String, height: CGFloat) {
    let box = page.bounds(for: .mediaBox)
    let picture = UIGraphicsImageRenderer(size: CGSize(width: box.width, height: height)).image {
      context in
      UIColor.white.setFill()
      context.fill(CGRect(x: 0, y: 0, width: box.width, height: height))
      context.cgContext.translateBy(x: 0, y: box.height)
      context.cgContext.scaleBy(x: 1, y: -1)
      page.draw(with: .mediaBox, to: context.cgContext)
    }
    if let data = picture.pngData() { Attachment.record(data, named: name) }
  }

  private func paged(_ html: String, rule: String?) async throws -> Data {
    var copy = SandboxPreparer.prepare(html)
    if let rule {
      copy = copy.replacing(
        SandboxPreparer.printRule, with: "<style media=\"print\">\(rule)</style>")
    }
    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    window.addSubview(webView)
    window.isHidden = false
    defer { window.isHidden = true }
    webView.loadHTMLString(copy, baseURL: nil)
    for _ in 0..<150 {
      if !webView.isLoading, webView.estimatedProgress >= 1 { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    try await Task.sleep(for: .milliseconds(200))
    let controller = ReaderController()
    controller.attach(webView)
    return try #require(await controller.pagedPDF(paper: .a4))
  }
}
