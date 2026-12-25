import Foundation
import Testing

@testable import Core

@Suite("The text of a note")
struct ReadableTextTests {
  private func text(_ html: String) -> String { ReadableText(html: html).text }

  @Test("Paragraphs, lists and cells stay apart; words in one line stay together")
  func lines() {
    let html = """
      <!DOCTYPE html><html><head><title>Not me</title></head><body>
      <h1>Cell&nbsp;division</h1><p>Mito<b>sis</b> makes <a href="#x">two</a>
      cells.</p><ul><li>Prophase<li>Meta&shy;phase</ul>
      <table><tr><td>2n</td><td>4n</td></tr></table>a &lt;b&gt; 3 < 5<br>end</body></html>
      """
    let lines = text(html).replacing("\u{AD}", with: "").split(separator: "\n").map(String.init)
    #expect(
      lines == [
        "Cell division", "Mitosis makes two", "cells.", "- Prophase", "- Metaphase", "2n 4n",
        "a <b> 3 < 5", "end",
      ])
  }

  @Test(
    "Code and hidden parts are not read",
    arguments: [
      "<script>if (a < b) { x = '<p>no</p>' }</script>",
      "<style>p::after { content: 'no' }</style>",
      "<!-- no <p>no</p> -->", "<svg><text>no</text></svg>",
      "<template><div>no</div></template>", "<noscript>no</noscript>",
      "<div hidden>no<div>no</div>no</div>", "<div class=a hidden=\"\">no</div>",
      "<DIV HIDDEN>no</div>", "<p title=\"a > no\"></p>", "<iframe srcdoc='<p>no'>no</iframe>",
    ])
  func leftOut(part: String) {
    #expect(text("<body><p>a</p>\(part)<p>b</p></body>") == "a\nb")
  }

  @Test("A word that only looks like hidden hides nothing")
  func notHidden() {
    #expect(text("<p class=\"hidden\">a</p><p data-hidden>b</p><input hidden>c") == "a\nb\nc")
  }

  @Test("Hidden paragraphs and a head without end tags hide only themselves")
  func withoutEndTags() {
    #expect(text("<head><title>t</title><meta charset=utf-8><body>a<p hidden>no<p>b") == "a\nb")
  }

  @Test("The text of the quiz site is there, its code is not")
  func quizSite() {
    let text = text(Fixtures.quizSite)
    #expect(text.hasPrefix("Mitoz ve Mayoz") && text.contains("Kontrol et"))
    #expect(!text.contains("font-family") && !text.contains("localStorage"))
  }

  @Test("Letters written by name")
  func letterNames() {
    let html =
      "Pr&uuml;fung &ccedil;ok &Idot;&inodot;&scedil;&gbreve; Stra&szlig;e &eacute;t&eacute; &foo;"
    #expect(text(html) == "Prüfung çok İışğ Straße été &foo;")
  }

  @Test("A page that ends in the middle still gives what came before")
  func unfinished() {
    for end in ["<", "</", "<p", "<!--", "<script>x", "<p title=\"", "<div hidden>x", "<!"] {
      #expect(text("<p>a</p>\(end)").hasPrefix("a"), "\(end)")
    }
    #expect(text("").isEmpty)
    #expect(text("<div id=app></div><script>draw()</script>").isEmpty)
  }

  @Test("A very long note is cut and says so")
  func cut() {
    let short = ReadableText(html: "<p>ğüşiöç</p>", maxLength: 6)
    #expect(short == ReadableText(html: "ğüşiöç") && !short.isCut)
    let long = ReadableText(html: "<p>ğüşiöçx</p>", maxLength: 6)
    #expect(long.text == "ğüşiöç" && long.isCut)
    let huge = ReadableText(html: String(repeating: "<p>word</p>", count: 200_000))
    #expect(huge.text.count == ReadableText.maxLength && huge.isCut)
  }

  @Test(
    "Unfinished and repeated tags take no longer than others",
    arguments: [
      "<", "<p ", "<p hidden>", "<!--", "<script>", "<div \"", "</p", "<svg><svg>", "&amp;",
      "<a '>",
    ])
  func staysInProportion(piece: String) {
    let html = String(repeating: piece, count: 2_000_000 / piece.utf8.count)
    let start = ContinuousClock.now
    _ = ReadableText(html: html)
    #expect(ContinuousClock.now - start < .seconds(20))
  }

  @Test(
    "Every sample note has text to make a quiz from",
    arguments: CorpusTests.expectations.map(\.file))
  func samples(file: String) throws {
    let data = try Data(contentsOf: CorpusTests.directory.appending(path: file))
    let found = text(try DocumentDecoder.decode(data).text)
    #expect(!found.contains("localStorage") && !found.contains("font-family"), "\(found)")
  }
}
