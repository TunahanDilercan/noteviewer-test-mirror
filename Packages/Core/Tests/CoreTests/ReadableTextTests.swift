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

  @Test(
    "A hidden part ends where a browser ends it",
    arguments: [
      ("<ul><li hidden>no<ul><li>no</li></ul>no</li><li>b</ul>", "- b"),
      ("<ul><li>a<li hidden>no</ul><p>b</p>", "- a\nb"),
      ("<div><p hidden>no</div>b", "b"),
      ("<p hidden>no<h2>b</h2>", "b"),
      ("<table><tr><td>a<td hidden>no<tr><td>b</table>", "a\nb"),
      ("<table><tr hidden><td>no</td><td>no<table><tr><td>no</table></tr></table>b", "b"),
      ("<table><tbody><tr hidden><td>no</tbody><tbody><tr><td>b</table>", "b"),
      ("<dl><dt>a<dd hidden>no<dt>b</dl>", "a\nb"),
      ("<select><option>a<option hidden>no</select>b", "a\nb"),
      ("<div hidden><script>s='</div>'</script>no</div>b", "b"),
      ("<div hidden><script>s='<div>'</script>no</div>b", "b"),
      ("<div hidden><i title='</div>'>no</i></div>b", "b"),
    ])
  func hiddenEnds(html: String, expected: String) {
    #expect(text(html) == expected)
  }

  @Test("A drawing without an end tag hides nothing that follows")
  func closedDrawing() {
    #expect(text("a<svg id=\"c\"/><p>b</p>") == "a\nb")
    #expect(text("a<svg><svg/><style/><path/></svg><p>b</p><svg></svg>c") == "a\nb\nc")
  }

  @Test("A quote too many ends with its tag")
  func strayQuotes() {
    #expect(text("<div class=\"box\"\">a</div><p class=\"x\">b</p>") == "a\nb")
    #expect(text("<p title = 'a > no'>a</p><p it's>b</p><p title='x' hidden>no</p>") == "a\nb")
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
    // Signs of maths, no letters with a dot.
    #expect(text("m &sdot; a &odot; &tdot; &zdot;&Cdot;") == "m ⋅ a ⊙ &tdot; żĊ")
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
      "<a '>", "<svg/>", "<li hidden>", "<td hidden><ul>", "<div hidden><script>",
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
