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

  private static func dark(_ content: String) -> String {
    """
    <!DOCTYPE html><html><head><title>Dark</title><style>
    body { margin: 0; font: 30px sans-serif; background: #101010; color: #ffffff }
    </style></head><body>\(content)</body></html>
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

  /// Many notes set their colours on a box around everything, not on the body.
  @Test("A dark box around the whole note is white paper too")
  func darkWrapperIsWhitePaper() async throws {
    let page = try await firstPage(
      of: Self.dark("<div style='background: #0f172a; color: #e2e8f0'><p>Words to read</p></div>"))
    let dark = page.rows(with: PagePixels.dark)
    #expect(dark > 5 && dark < 60, "dark words on white paper: \(dark) rows")
  }

  /// A title with a gradient has transparent letters over a background.
  @Test("A title with a gradient can be read on paper")
  func gradientTitleCanBeRead() async throws {
    let page = try await firstPage(
      of: Self.dark(
        """
        <h1 style="background: linear-gradient(90deg, #f0f, #0ff); color: transparent;
          -webkit-background-clip: text; -webkit-text-fill-color: transparent">Cells</h1>
        <p style="font-size: 1px">Small words that are not seen in the count</p>
        """))
    #expect(page.rows(with: PagePixels.dark) > 15)
  }

  @Test("Coloured words of a dark note keep their colour in a darker shade")
  func colouredWordsKeepTheirColour() async throws {
    let page = try await firstPage(
      of: Self.dark("<p>Words to read</p><p style='color: #4ade80'>Right answer</p>"))
    #expect(page.rows(with: { $0 < 90 && $1 > 90 && $1 < 170 && $2 < 110 }) > 5)
  }

  /// White lines on white paper would not be seen.
  @Test("A drawing of a dark note stays on its dark background")
  func drawingKeepsItsBackground() async throws {
    let page = try await firstPage(
      of: Self.dark(
        """
        <p>Words to read</p><svg width="200" height="150" viewBox="0 0 200 150">
        <rect x="20" y="50" width="100" height="50" fill="#ff0000"/></svg>
        """))
    #expect(page.rows(with: PagePixels.dark) > 100)
    #expect(page.rows(with: PagePixels.red) > 30)
  }

  @Test("A light note with a few white words in a coloured box keeps the box")
  func fewLightWordsAreNotADarkNote() async throws {
    let page = try await firstPage(
      of: Self.note(".box { color: #fff }").replacing(
        "<div class=\"box\"></div>", with: "<div class=\"box\">A</div>"))
    #expect(page.rows(with: PagePixels.red) > 40)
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
