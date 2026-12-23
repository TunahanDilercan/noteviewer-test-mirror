import Testing

@testable import Core

@Suite("DocumentInspector")
struct DocumentInspectorTests {
  @Test("Title comes from <title>, then <h1>")
  func title() {
    #expect(DocumentInspector.title(of: Fixtures.quizSite) == "Hücre Bölünmesi")
    let h1Only = "<html><body><h1> Kuvvet  ve Hareket </h1></body></html>"
    #expect(DocumentInspector.title(of: h1Only) == "Kuvvet ve Hareket")
  }

  @Test("Title strips nested tags and decodes entities")
  func titleCleanup() {
    let html = "<body><h1 class=\"x\">Newton&#39;s <em>Laws</em> &amp; Motion</h1></body>"
    #expect(DocumentInspector.title(of: html) == "Newton's Laws & Motion")
  }

  @Test("Falls back to a cleaned file name, then nil")
  func titleFallback() {
    let html = "<html><body><p>x</p></body></html>"
    #expect(
      DocumentInspector.title(of: html, fallbackFilename: "mitoz-testi_v2.html") == "mitoz testi v2"
    )
    #expect(DocumentInspector.title(of: html, fallbackFilename: "---.html") == nil)
    #expect(DocumentInspector.title(of: html) == nil)
  }

  @Test("Long titles are clipped")
  func titleClipped() throws {
    let long = String(repeating: "a", count: 300)
    let title = try #require(DocumentInspector.title(of: "<title>\(long)</title>"))
    #expect(title.count == DocumentInspector.maxTitleLength)
  }

  @Test("Visible text has no CSS, JS or head content")
  func visibleText() {
    let text = DocumentInspector.visibleText(of: Fixtures.quizSite)
    #expect(text.hasPrefix("Mitoz ve Mayoz"))
    #expect(text.contains("Kontrol et"))
    #expect(!text.contains("font-family"))
    #expect(!text.contains("localStorage"))
    #expect(!text.contains("Hücre Bölünmesi"))
  }

  @Test("Visible text drops comments and SVG")
  func visibleTextDropsCommentsAndSVG() {
    let html = "<body><!-- secret --><svg><text>chart</text></svg><p>A&nbsp;B</p></body>"
    #expect(DocumentInspector.visibleText(of: html) == "A B")
  }

  @Test("Language and viewport")
  func languageAndViewport() {
    #expect(DocumentInspector.language(of: Fixtures.quizSite) == "tr")
    #expect(DocumentInspector.language(of: "<html class='x' LANG='pt-BR'>") == "pt-BR")
    #expect(DocumentInspector.language(of: "<html>") == nil)
    #expect(!DocumentInspector.hasViewport(Fixtures.quizSite))
    #expect(DocumentInspector.hasViewport("<meta name='viewport' content='width=device-width'>"))
  }
}
