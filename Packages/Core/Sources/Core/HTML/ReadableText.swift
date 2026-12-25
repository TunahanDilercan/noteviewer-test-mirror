import Foundation

/// What a student reads in a note, as plain lines: the text a quiz is made from. Scripts,
/// styles and sections marked `hidden` stay out. What a script would draw is not there.
public struct ReadableText: Equatable, Sendable {
  /// A long chapter has about 60 000 letters; more than that no AI chat takes in one paste.
  public static let maxLength = 60_000

  public let text: String
  /// The note went on after `maxLength`.
  public let isCut: Bool

  public init(html: String, maxLength: Int = Self.maxLength) {
    // Room for entities and spaces that shrink later, and none for a page without an end.
    let found = html.withHTMLBytes { Reader(html: $0, limit: maxLength * 8).read() }
    let lines = HTMLEntities.decode(String(decoding: found.bytes, as: UTF8.self))
      .split(whereSeparator: \.isNewline)
      .map { String($0).collapsingWhitespace }
      .filter { !$0.isEmpty && $0 != "-" }
    let whole = lines.joined(separator: "\n")
    text = String(whole.prefix(maxLength))
    isCut = found.isCut || text.utf8.count < whole.utf8.count
  }

  private struct Reader {
    private static let newline = UInt8(ascii: "\n")
    /// Elements whose content is not read.
    private static let silent: [StaticString] = [
      "title", "script", "style", "noscript", "template", "svg", "iframe", "object",
    ]
    /// Elements inside a line; every other one starts a new line.
    private static let inline: [StaticString] = [
      "a", "abbr", "b", "bdi", "bdo", "cite", "code", "data", "del", "dfn", "em", "font", "i",
      "ins", "kbd", "mark", "q", "s", "samp", "small", "span", "strong", "sub", "sup", "time",
      "u", "var", "wbr",
    ]
    /// Elements without an end tag: `hidden` on them hides nothing that follows.
    private static let void: [StaticString] = [
      "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source",
      "track", "wbr",
    ]

    /// Elements that may go without an end tag: the next one of their kind ends them.
    private static let endless: [StaticString] = [
      "p", "li", "dt", "dd", "tr", "td", "th", "option",
    ]

    let html: HTMLBytes
    let limit: Int
    private var bytes: [UInt8] = []

    init(html: HTMLBytes, limit: Int) {
      self.html = html
      self.limit = limit
    }

    func read() -> (bytes: [UInt8], isCut: Bool) {
      var reader = self
      var index = 0
      while index < html.count {
        guard reader.bytes.count < limit else { return (reader.bytes, true) }
        let open = html.next(UInt8(ascii: "<"), from: index) ?? html.count
        let end = min(open, index + limit)
        reader.bytes.append(contentsOf: html[index..<end])
        guard open < html.count else { break }
        index = reader.afterTag(at: open)
      }
      return (reader.bytes, false)
    }

    /// Reads what opens at `open` and returns where reading goes on.
    private mutating func afterTag(at open: Int) -> Int {
      if html.has("<!--", at: open) { return afterComment(from: open + 4) }
      let first = open + 1
      guard first < html.count else { return html.count }
      let isEnd = html[first] == UInt8(ascii: "/")
      let start = isEnd ? first + 1 : first
      guard start < html.count, isLetter(html[start]) else {
        if isEnd || html[first] == UInt8(ascii: "!") || html[first] == UInt8(ascii: "?") {
          return html.next(UInt8(ascii: ">"), from: first).map { $0 + 1 } ?? html.count
        }
        bytes.append(html[open])  // "3 < 5"
        return first
      }
      var nameEnd = start
      while nameEnd < html.count, isNamePart(html[nameEnd]) { nameEnd += 1 }
      let name = start..<nameEnd
      let tag = closing(from: nameEnd)
      if !isEnd {
        if contains(Self.silent, name) { return afterElement(name, from: tag.end) }
        if tag.isHidden, !contains(Self.void, name) { return afterElement(name, from: tag.end) }
      }
      separate(name, isEnd: isEnd)
      return tag.end
    }

    private mutating func separate(_ name: Range<Int>, isEnd: Bool) {
      if contains(Self.inline, name) { return }
      if contains(["td", "th", "button", "label", "option"], name) {
        bytes.append(contentsOf: [0x20, 0x20])
        return
      }
      bytes.append(Self.newline)
      if !isEnd, contains(["li"], name) { bytes.append(contentsOf: [0x2D, 0x20]) }
    }

    /// The end of a tag; a `>` inside quotes is not it.
    private func closing(from start: Int) -> (end: Int, isHidden: Bool) {
      var index = start
      var isHidden = false
      while index < html.count {
        let byte = html[index]
        if byte == UInt8(ascii: ">") { return (index + 1, isHidden) }
        if byte.isQuote {
          guard let quote = html.next(byte, from: index + 1) else { break }
          index = quote + 1
          continue
        }
        if html.has("hidden", at: index), index > start, html[index - 1].isSpace {
          let after = index + 6
          let isWhole = after >= html.count || !isNamePart(html[after])
          isHidden = isHidden || isWhole
        }
        index += 1
      }
      return (html.count, isHidden)
    }

    /// Where the element ends, others of the same name inside it included. One without an
    /// end goes on to the end of the page, as in a browser.
    private func afterElement(_ name: Range<Int>, from start: Int) -> Int {
      let isCode = contains(["script", "style", "title", "iframe"], name)
      let isEndless = contains(Self.endless, name)
      var depth = 1
      var index = start
      while let open = html.next(UInt8(ascii: "<"), from: index) {
        index = open + 1
        guard index < html.count else { break }
        if !isCode, html.has("<!--", at: open) {
          index = afterComment(from: open + 4)
        } else if html[index] == UInt8(ascii: "/"), isSame(name, at: index + 1) {
          depth -= 1
          let end = html.next(UInt8(ascii: ">"), from: index).map { $0 + 1 } ?? html.count
          if depth == 0 { return end }
          index = end
        } else if !isCode, isSame(name, at: index) {
          if isEndless { return open }
          depth += 1
        }
      }
      return html.count
    }

    private func afterComment(from start: Int) -> Int {
      var index = start
      while let dash = html.next(UInt8(ascii: ">"), from: index) {
        if dash >= start + 2, html.has("--", at: dash - 2) { return dash + 1 }
        index = dash + 1
      }
      return html.count
    }

    private func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte | 0x20) }

    private func isNamePart(_ byte: UInt8) -> Bool {
      byte.isWordPart || byte == UInt8(ascii: "-")
    }

    private func isSame(_ name: Range<Int>, at offset: Int) -> Bool {
      let end = offset + name.count
      guard end <= html.count, end == html.count || !isNamePart(html[end]) else { return false }
      return name.indices.allSatisfy {
        html[$0] | 0x20 == html[offset + $0 - name.lowerBound] | 0x20
      }
    }

    private func contains(_ names: [StaticString], _ name: Range<Int>) -> Bool {
      names.contains { $0.utf8CodeUnitCount == name.count && html.has($0, at: name.lowerBound) }
    }
  }
}
