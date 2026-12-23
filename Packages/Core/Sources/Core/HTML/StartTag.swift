/// One HTML start tag, located by byte offsets so a single attribute can be replaced
/// without touching anything else in the document.
struct StartTag {
  struct Attribute {
    /// Lower-cased.
    var name: String
    /// The attribute with its value and quotes.
    var range: Range<Int>
    /// The value without quotes; `nil` for `defer` and the like.
    var value: Range<Int>?
  }

  /// Lower-cased.
  var name: String
  var attributes: [Attribute]
  /// The offset after the closing `>`.
  var end: Int

  func attribute(_ name: String) -> Attribute? {
    // A repeated attribute is ignored by browsers: the first one counts.
    attributes.first { $0.name == name }
  }

  /// Elements whose content is text: markup written there is not a tag.
  private static let textElements: Set<String> = ["script", "style", "textarea", "title"]

  /// The start tags of a document in order, without those written inside comments and
  /// `textElements`.
  static func scan(_ html: [UInt8]) -> [StartTag] {
    var tags: [StartTag] = []
    var index = 0
    while let open = html[index...].firstIndex(of: UInt8(ascii: "<")) {
      if html[open...].starts(with: "<!--".utf8) {
        index = html.offset(after: "-->", from: open + 4)
      } else if open + 1 < html.count, html[open + 1].isASCIILetter {
        // An unfinished tag takes the rest of the document with it.
        guard let tag = StartTag(at: open, in: html) else { break }
        tags.append(tag)
        index =
          textElements.contains(tag.name) ? html.endTag(tag.name, from: tag.end) : tag.end
      } else {
        index = open + 1
      }
    }
    return tags
  }

  /// The tag opening at `open` (its `<`, a letter follows), or `nil` when the document
  /// ends before the tag does.
  private init?(at open: Int, in html: [UInt8]) {
    var index = open + 1
    let nameEnd = html.offset(from: index) { $0.isHTMLSpace || $0 == .slash || $0 == .close }
    name = html.lowercasedText(index..<nameEnd)
    attributes = []
    index = nameEnd
    while true {
      index = html.offset(from: index) { !$0.isHTMLSpace && $0 != .slash }
      guard index < html.count else { return nil }
      if html[index] == .close {
        end = index + 1
        return
      }
      let attribute = Attribute(at: index, in: html)
      attributes.append(attribute)
      index = attribute.range.upperBound
    }
  }
}

extension StartTag.Attribute {
  fileprivate init(at start: Int, in html: [UInt8]) {
    // The first character belongs to the name even if it is "=" (HTML standard).
    let nameEnd = html.offset(from: start + 1) {
      $0.isHTMLSpace || $0 == .slash || $0 == .close || $0 == .equals
    }
    name = html.lowercasedText(start..<nameEnd)
    let sign = html.offset(from: nameEnd) { !$0.isHTMLSpace }
    guard sign < html.count, html[sign] == .equals else {
      range = start..<nameEnd
      return
    }
    let first = html.offset(from: sign + 1) { !$0.isHTMLSpace }
    if first < html.count, html[first] == .doubleQuote || html[first] == .singleQuote {
      let quote = html[first]
      let last = html.offset(from: first + 1) { $0 == quote }
      value = (first + 1)..<last
      range = start..<min(last + 1, html.count)
    } else {
      let last = html.offset(from: first) { $0.isHTMLSpace || $0 == .close }
      value = first..<last
      range = start..<last
    }
  }
}

extension UInt8 {
  fileprivate static let slash = UInt8(ascii: "/")
  fileprivate static let close = UInt8(ascii: ">")
  fileprivate static let equals = UInt8(ascii: "=")
  fileprivate static let doubleQuote = UInt8(ascii: "\"")
  fileprivate static let singleQuote = UInt8(ascii: "'")

  fileprivate var isHTMLSpace: Bool {
    switch self {
    case 0x20, 0x09, 0x0A, 0x0C, 0x0D: true
    default: false
    }
  }
  fileprivate var isASCIILetter: Bool {
    (0x41...0x5A).contains(self) || (0x61...0x7A).contains(self)
  }
}

extension [UInt8] {
  /// The first offset at or after `start` whose byte matches; `count` when none does.
  fileprivate func offset(from start: Int, where matches: (UInt8) -> Bool) -> Int {
    var index = start
    while index < count, !matches(self[index]) { index += 1 }
    return Swift.min(index, count)
  }

  /// Where the ASCII `text` (lower case) starts at or after `start`, ignoring case.
  func offset(before text: String, from start: Int) -> Int {
    let wanted = Array(text.utf8)
    guard let first = wanted.first else { return start }
    var index = start
    while index + wanted.count <= count {
      if self[index] | 0x20 == first | 0x20,
        zip(self[index...], wanted).allSatisfy({ $0 == $1 || ($0 | 0x20) == $1 })
      {
        return index
      }
      index += 1
    }
    return count
  }

  /// Where `</name` followed by a space, `/` or `>` starts; the end when it is missing.
  fileprivate func endTag(_ name: String, from start: Int) -> Int {
    var index = start
    while true {
      index = offset(before: "</" + name, from: index)
      let next = index + 2 + name.utf8.count
      guard next < count else { return count }
      if self[next].isHTMLSpace || self[next] == .slash || self[next] == .close { return index }
      index = next
    }
  }

  fileprivate func offset(after text: String, from start: Int) -> Int {
    Swift.min(offset(before: text, from: start) + text.utf8.count, count)
  }

  fileprivate func lowercasedText(_ range: Range<Int>) -> String {
    String(decoding: self[range], as: UTF8.self).lowercased()
  }
}
