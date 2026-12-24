import Foundation
import PDFKit
import Testing
import UIKit

/// Print leaves backgrounds out to save ink. The pages to write on must still show the
/// boxes, highlights and chosen answers of a note, and white paper for a note designed dark.
@MainActor
@Suite("Colours on the pages to write on", .serialized)
struct PaperColourTests {
  private static func note(_ css: String) -> String {
    """
    <!DOCTYPE html><html><head><title>Colours</title><style>
    body { margin: 0; font: 30px sans-serif }
    .box { width: 100px; height: 100px; background: #ff0000 }
    \(css)
    </style></head><body><p>Words to read</p><div class="box"></div></body></html>
    """
  }

  private func firstPage(
    of html: String, style: UIUserInterfaceStyle = .light, before script: String? = nil
  ) async throws -> PagePixels {
    let reader = try await HostedReader(html: html, style: style)
    defer { reader.close() }
    let deadline = ContinuousClock.now + .seconds(80)
    while ContinuousClock.now < deadline {
      if reader.webView?.url != nil, reader.webView?.isLoading == false {
        if let script { _ = try await reader.webView?.answer(to: script) }
        if let data = await reader.controller.pagedPDF(paper: .a4) {
          return try PagePixels(try #require(PDFDocument(data: data)?.page(at: 0)))
        }
      }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw NoPage()
  }

  private struct NoPage: Error {}

  @Test("A coloured box is on paper")
  func boxIsOnPaper() async throws {
    let page = try await firstPage(of: Self.note(""))
    #expect(page.rows(with: PagePixels.red) > 40)
    #expect(page.rows(with: PagePixels.dark) > 5, "the words")
  }

  @Test("The colour of the chosen answer is on paper")
  func chosenAnswerIsOnPaper() async throws {
    let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "samples/corpus/tr-quiz-tailwind-cdn.html")
    let page = try await firstPage(
      of: String(contentsOf: sample, encoding: .utf8),
      before: "document.querySelector('[data-right]').click(); 'tapped'")
    #expect(page.rows(with: PagePixels.green) > 20)
  }

  /// White words on a dark page would leave no room for a pen: dark words on white paper.
  @Test(
    "A note designed dark is white paper with dark words",
    arguments: ["rgb(255, 255, 255)", "oklch(0.98 0 0)"], [UIUserInterfaceStyle.light, .dark])
  func darkDesignIsWhitePaper(text: String, style: UIUserInterfaceStyle) async throws {
    let css = "html, body { background: #101010; min-height: 100vh } body { color: \(text) }"
    let page = try await firstPage(of: Self.note(css), style: style)
    let dark = page.rows(with: PagePixels.dark)
    #expect(dark > 5, "the words can be read")
    #expect(dark < 60, "the page is not dark: \(dark) rows")
  }

  @Test("A note that follows the dark mode of the device is light on paper, with its colours")
  func followingDesignKeepsColours() async throws {
    let css = """
      :root { color-scheme: light dark }
      @media (prefers-color-scheme: dark) { body { background: #000; color: #fff } }
      """
    let page = try await firstPage(of: Self.note(css), style: .dark)
    #expect(page.rows(with: PagePixels.red) > 40)
    let dark = page.rows(with: PagePixels.dark)
    #expect(dark > 5 && dark < 60, "dark words on white paper: \(dark) rows")
  }

  @Test("A note's own print rule wins")
  func ownRuleWins() async throws {
    let page = try await firstPage(
      of: Self.note(":root { -webkit-print-color-adjust: economy; print-color-adjust: economy }"))
    #expect(page.rows(with: PagePixels.red) == 0)
  }
}
