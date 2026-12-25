import Foundation
import Testing

@testable import Core

@Suite("HTML read as bytes")
struct HTMLBytesTests {
  /// Pieces that make and break every pattern, put together at random.
  private static let pieces = [
    "<script", "<SCRIPT ", "</script>", "<scripts", "<link", "<img ", "<iframe ", "<frame ",
    "<video ", "<source ", "<embed ", "<html", "<html>", "<HTML lang=\"tr\">", "</html>",
    "</HTML \n>", "<!DOCTYPE html>", "<!doctype  html", "<title>", "</title>", "<title x>",
    "<h1>", "</h1 >", "<meta ", "name=\"viewport\"", "name=viewport", "name = 'other'", " src=",
    " src = ", " SRC=\"", " data-src=", " href=", " href='", " rel=stylesheet", " rel=\"icon\"",
    " rel=preconnect", " rel=\"preload\" as=font", " lang=de", " lang=\"pt-BR\"", " lang=\"\"",
    "https://a.io/x.js", "http://b.io/f.woff2?v=1", "//c.io/p.png", "local.css", "data:x;base64,AA",
    "\"", "'", ">", " >", "/>", " ", "\n", "=", "(", ")", ";", "```", "&amp;", "ğüş", "日本", "a",
    "@import ", "@import url(", "@IMPORT \"", "url(", "url( '", "URL(\"", "from ", "from \"",
    "import(", "import ( '", "import x from '", "x", "{", "}", "<", "</", "<!--", "-->",
  ]

  @Test("Finds the same as the patterns it replaced", arguments: 0..<48)
  func sameAsPatterns(seed: Int) {
    var random = SeededRandom(seed: UInt64(seed))
    for _ in 0..<100 {
      let count = Int.random(in: 1...30, using: &random)
      let html = (0..<count).map { _ in Self.pieces.randomElement(using: &random) ?? "" }.joined()
      compare(html)
    }
  }

  @Test("Finds the same in the sample files", arguments: CorpusTests.expectations.map(\.file))
  func sameInSamples(file: String) throws {
    let data = try Data(contentsOf: CorpusTests.directory.appending(path: file))
    compare(try DocumentDecoder.decode(data).text)
  }

  /// 4 MB, half of what a note can be, and one `>` at the very end. Looking for it again
  /// from each tag took minutes.
  @Test(
    "Tags that share one end take no longer than others",
    arguments: ["<img src=data:, ", "<script src=data:, ", "<meta name=a "])
  func sharedEnd(tag: String) {
    let html = String(repeating: tag, count: 4_000_000 / tag.utf8.count) + ">"
    let started = ContinuousClock.now
    _ = DependencyScanner.scan(html)
    _ = DocumentInspector.hasViewport(html)
    #expect(ContinuousClock.now - started < .seconds(20))
  }

  private func compare(_ html: String) {
    let found = DependencyScanner.scan(html).map(\.url).filter { !$0.hasPrefix("#") }
    #expect(found == RegexReference.addresses(html).filter { !$0.hasPrefix("#") }, "\(html)")
    #expect(HTMLDocumentExtractor.extract(from: html) == RegexReference.extract(html), "\(html)")
    for tag in ["title", "h1"] {
      let text = tag == "h1" ? html.firstElementText("h1") : html.firstElementText("title")
      #expect(text == RegexReference.elementText(tag, in: html), "\(html)")
    }
    #expect(DocumentInspector.language(of: html) == RegexReference.language(html), "\(html)")
    #expect(DocumentInspector.hasViewport(html) == RegexReference.hasViewport(html), "\(html)")
    let render = SandboxPreparer.prepare(html)
    let split = RegexReference.doctypeEnd(html)
    #expect(render.utf8.prefix(split).elementsEqual(html.utf8.prefix(split)), "\(html)")
    #expect(render.utf8.dropFirst(split).starts(with: "<meta charset=\"utf-8\">".utf8), "\(html)")
  }

  /// A note must not be able to hold the app up: the time grows with the size only. With
  /// a search that starts over for every tag these take minutes.
  @Test(
    "Unfinished and repeated tags take no longer than others",
    arguments: [
      "<img ", "<script src ", "<link ", "<html ", "<meta name ", "<title>", "<h1", "url(",
      "@import url( ", "import (", "from '", "<!doctype ", "</html ", "'https:", "<iframe src=",
    ])
  func staysInProportion(piece: String) {
    let html = "<html><body>" + String(repeating: piece, count: 500_000 / piece.utf8.count)
    let start = ContinuousClock.now
    _ = try? DocumentPreparer.prepare(.file(Data(html.utf8), filename: nil))
    #expect(ContinuousClock.now - start < .seconds(20))
  }
}

/// The same pages in every run, so a failure can be repeated.
private struct SeededRandom: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1 }

  mutating func next() -> UInt64 {
    state ^= state << 13
    state ^= state >> 7
    state ^= state << 17
    return state
  }
}
