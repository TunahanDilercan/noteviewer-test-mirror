import Testing

@testable import Core

@Suite("HTMLDocumentExtractor")
struct HTMLDocumentExtractorTests {
  @Test(
    "Recognises documents starting with DOCTYPE or <html>",
    arguments: [
      Fixtures.quizSite,
      "  <html><body>x</body></html>",
      "\u{FEFF}<!doctype html><p>x</p>",
      "\n\t<!DOCTYPE HTML PUBLIC \"-//W3C//DTD HTML 4.01//EN\"><p>x</p>",
    ]
  )
  func recognisesDocuments(_ text: String) {
    #expect(HTMLDocumentExtractor.isFullDocument(text))
  }

  @Test(
    "Markdown and fragments are not documents",
    arguments: ["# Başlık\n\nMetin", "::: html\n<h1>x</h1>\n:::", "<div>x</div>", ""]
  )
  func rejectsNonDocuments(_ text: String) {
    #expect(!HTMLDocumentExtractor.isFullDocument(text))
  }

  @Test("Strips the AI preface and the Markdown fence")
  func stripsPrefaceAndFence() throws {
    let raw = "İşte ders sayfan:\n\n```html\n\(Fixtures.quizSite)\n```\n\nİyi çalışmalar!"
    let html = try #require(HTMLDocumentExtractor.extract(from: raw))
    #expect(html.hasPrefix("<!DOCTYPE html>"))
    #expect(html.hasSuffix("</html>"))
    #expect(!html.contains("İyi çalışmalar"))
  }

  @Test("Without a closing tag, drops the trailing fence")
  func dropsTrailingFence() {
    let raw = "```html\n<!DOCTYPE html><body><p>Yarım</p>\n```"
    #expect(HTMLDocumentExtractor.extract(from: raw) == "<!DOCTYPE html><body><p>Yarım</p>")
  }

  @Test("Keeps everything up to the last </html>")
  func keepsUpToLastClosingTag() throws {
    let raw = "<html><body><pre>&lt;/html&gt;</pre></body></HTML >\ntrailing note"
    let html = try #require(HTMLDocumentExtractor.extract(from: raw))
    #expect(html.hasSuffix("</HTML >"))
  }

  @Test(
    "Returns nil without a document marker",
    arguments: ["Sadece düz bir not <b>kalın</b>", "   ", ""]
  )
  func nilWithoutMarker(_ raw: String) {
    #expect(HTMLDocumentExtractor.extract(from: raw) == nil)
  }

  @Test(
    "The quick check agrees with the extraction",
    arguments: [
      "Sadece düz bir not <b>kalın</b>", "   ", "", "<htmlx>", "<HTML>", "<html", "<html \n",
      "<html \n>",
      "Sayfan: ```html\n<!DocType  html><p>Yarım</p>\n```", "\u{FEFF}\n<html lang=\"tr\"><p>a</p>",
    ]
  )
  func quickCheckAgrees(_ raw: String) {
    let isFound = HTMLDocumentExtractor.extract(from: raw) != nil
    #expect(HTMLDocumentExtractor.containsDocument(raw) == isFound)
  }
}
