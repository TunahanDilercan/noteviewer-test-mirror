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

    /// Elements whose content is no HTML: only their own end tag counts in it.
    private static let code: [StaticString] = ["script", "style", "title", "iframe", "noscript"]
    /// Elements that may go without an end tag.
    private static let endless: [StaticString] = [
      "p", "li", "dt", "dd", "tr", "td", "th", "option",
    ]
    /// Elements that others stand in. Their end tag also ends an open paragraph or cell.
    private static let containers: [StaticString] = [
      "ul", "ol", "menu", "dl", "table", "select", "div", "section", "article", "main", "aside",
      "nav", "header", "footer", "details", "figure", "blockquote", "form", "fieldset", "dialog",
      "body", "html",
    ]
    private static let rows: [StaticString] = ["tr", "tbody", "thead", "tfoot"]
    private static let entries: [StaticString] = ["li", "dt", "dd", "td", "th"]
    /// These end a paragraph too, like the containers, rows and entries.
    private static let blocks: [StaticString] = [
      "h1", "h2", "h3", "h4", "h5", "h6", "hr", "p", "pre", "address", "figcaption",
    ]

    private struct Tag {
      let name: Range<Int>
      let isEnd: Bool
      /// The first byte after its `>`.
      let end: Int
      let isHidden: Bool
      /// `<svg/>`. HTML follows it in drawings only.
      let isClosed: Bool
    }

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
      guard let tag = tag(at: open) else {
        let next = open + 1
        if ["</", "<!", "<?"].contains(where: { html.has($0, at: open) }) {
          return html.next(UInt8(ascii: ">"), from: next).map { $0 + 1 } ?? html.count
        }
        bytes.append(html[open])  // "3 < 5"
        return next
      }
      let isSilent = contains(Self.silent, tag.name)
      if !tag.isEnd, isSilent || (tag.isHidden && !contains(Self.void, tag.name)) {
        return afterElement(tag)
      }
      separate(tag.name, isEnd: tag.isEnd)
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

    private func tag(at open: Int) -> Tag? {
      guard open + 1 < html.count else { return nil }
      let isEnd = html[open + 1] == UInt8(ascii: "/")
      let start = isEnd ? open + 2 : open + 1
      guard start < html.count, isLetter(html[start]) else { return nil }
      var index = start
      while index < html.count, isNamePart(html[index]) { index += 1 }
      let name = start..<index
      var isHidden = false
      /// The last byte that is no space.
      var last = html[index - 1]
      while index < html.count {
        let byte = html[index]
        if byte == UInt8(ascii: ">") {
          let isClosed = last == UInt8(ascii: "/")
          return Tag(
            name: name, isEnd: isEnd, end: index + 1, isHidden: isHidden, isClosed: isClosed)
        }
        // A `>` in a quoted value is not the end. A quote anywhere else is only a letter.
        if byte.isQuote, last == UInt8(ascii: "=") {
          guard let quote = html.next(byte, from: index + 1) else { break }
          last = byte
          index = quote + 1
          continue
        }
        if last != UInt8(ascii: "="), html[index - 1].isSpace, html.has("hidden", at: index) {
          let after = index + 6
          isHidden = isHidden || after >= html.count || !isNamePart(html[after])
        }
        if !byte.isSpace { last = byte }
        index += 1
      }
      return Tag(name: name, isEnd: isEnd, end: html.count, isHidden: isHidden, isClosed: false)
    }

    /// Where the element ends, others of the same name inside it included. One without an
    /// end goes on to the end of the page, as in a browser.
    private func afterElement(_ element: Tag) -> Int {
      if contains(Self.code, element.name) { return afterCode(element) }
      if contains(Self.endless, element.name) { return afterEndless(element) }
      let isDrawing = contains(["svg"], element.name)
      if isDrawing, element.isClosed { return element.end }
      var depth = 1
      var index = element.end
      while let (_, tag) = nextTag(from: index) {
        index = tag.end
        if !tag.isEnd, isDrawing && tag.isClosed { continue }
        if isSame(tag.name, element.name) {
          depth += tag.isEnd ? -1 : 1
          if depth == 0 { return tag.end }
        } else if !tag.isEnd, contains(Self.code, tag.name) {
          index = afterCode(tag)
        }
      }
      return html.count
    }

    /// Where a paragraph, entry, row or cell ends: at its own end tag, or where the next
    /// one starts, or where what it stands in ends.
    private func afterEndless(_ element: Tag) -> Int {
      /// How many containers are open inside it.
      var inside = 0
      var index = element.end
      while let (open, tag) = nextTag(from: index) {
        index = tag.end
        if inside == 0 {
          if tag.isEnd, isSame(tag.name, element.name) { return tag.end }
          if ends(element.name, before: tag) { return open }
        }
        if contains(Self.containers, tag.name) {
          inside += tag.isEnd ? -1 : 1
        } else if !tag.isEnd, contains(Self.code, tag.name) {
          index = afterCode(tag)
        }
      }
      return html.count
    }

    private func ends(_ name: Range<Int>, before tag: Tag) -> Bool {
      let isParagraph = contains(["p"], name)
      if contains(Self.containers, tag.name) { return tag.isEnd || isParagraph }
      if contains(Self.rows, tag.name) { return !contains(["li", "dt", "dd"], name) }
      if contains(Self.entries, tag.name) {
        if isParagraph { return true }
        if tag.isEnd || contains(Self.rows, name) { return false }
        let isItem = contains(["li"], name)
        return isItem == contains(["li"], tag.name)
      }
      if contains(["option", "optgroup"], tag.name) { return contains(["option"], name) }
      return isParagraph && !tag.isEnd && contains(Self.blocks, tag.name)
    }

    /// Where a script or another element with no HTML in it ends.
    private func afterCode(_ element: Tag) -> Int {
      var index = element.end
      while let open = html.next(UInt8(ascii: "<"), from: index) {
        index = open + 1
        guard index < html.count, html[index] == UInt8(ascii: "/") else { continue }
        let end = index + 1 + element.name.count
        guard end <= html.count, end == html.count || !isNamePart(html[end]) else { continue }
        if isSame((index + 1)..<end, element.name) {
          return html.next(UInt8(ascii: ">"), from: end).map { $0 + 1 } ?? html.count
        }
      }
      return html.count
    }

    /// The next tag that is not in a comment.
    private func nextTag(from start: Int) -> (open: Int, tag: Tag)? {
      var index = start
      while let open = html.next(UInt8(ascii: "<"), from: index) {
        if html.has("<!--", at: open) {
          index = afterComment(from: open + 4)
        } else if let tag = tag(at: open) {
          return (open, tag)
        } else {
          index = open + 1
        }
      }
      return nil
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

    private func isSame(_ one: Range<Int>, _ other: Range<Int>) -> Bool {
      one.count == other.count
        && zip(one, other).allSatisfy { html[$0] | 0x20 == html[$1] | 0x20 }
    }

    private func contains(_ names: [StaticString], _ name: Range<Int>) -> Bool {
      names.contains { $0.utf8CodeUnitCount == name.count && html.has($0, at: name.lowerBound) }
    }
  }
}
