import Foundation

/// HTML searched as bytes. Everything looked for is ASCII, and an ASCII byte never occurs
/// inside another UTF-8 character. A regular expression walks a page letter by letter: a
/// large note took seconds, once in the share extension and again in the app.
typealias HTMLBytes = UnsafeBufferPointer<UInt8>

extension String {
  /// Copies nothing for a string that is stored as UTF-8 (every string made in Swift).
  func withHTMLBytes<Result>(_ body: (HTMLBytes) -> Result) -> Result {
    var text = self
    return text.withUTF8(body)
  }
}

extension UInt8 {
  /// ASCII white space, as in a regular expression's `\s`.
  var isSpace: Bool { self == 0x20 || (0x09...0x0D).contains(self) }

  var isQuote: Bool { self == UInt8(ascii: "\"") || self == UInt8(ascii: "'") }

  /// A letter, digit or `_`; every letter beyond ASCII counts.
  var isWordPart: Bool {
    switch self {
    case 0x30...0x39, 0x41...0x5A, 0x5F, 0x61...0x7A, 0x80...: true
    default: false
    }
  }
}

/// The end of each tag, asked for from front to back. Tags without a `>` of their own all
/// end at the same one; looked for each time, a small crafted page took minutes.
struct TagEnds {
  private let html: HTMLBytes
  private var last: Int?

  init(_ html: HTMLBytes) { self.html = html }

  /// The first `>` at or after `start`, or the end of the page. `start` never goes back.
  mutating func end(from start: Int) -> Int {
    if let last, last >= start { return last }
    let end = html.next(UInt8(ascii: ">"), from: start) ?? html.count
    last = end
    return end
  }
}

extension HTMLBytes {
  /// The offset of the next `byte` at or after `start`.
  func next(_ byte: UInt8, from start: Int) -> Int? {
    guard start < count, let base = baseAddress,
      let found = memchr(base + start, Int32(byte), count - start)
    else { return nil }
    return UnsafeRawPointer(found) - UnsafeRawPointer(base)
  }

  /// Whether the ASCII `text` (lower case) is at `offset`, ignoring case.
  func has(_ text: StaticString, at offset: Int) -> Bool {
    let length = text.utf8CodeUnitCount
    guard offset >= 0, offset + length <= count else { return false }
    for index in 0..<length {
      let wanted = text.utf8Start[index]
      let byte = self[offset + index]
      let isLetter = (0x61...0x7A).contains(wanted)
      guard byte == wanted || (isLetter && byte | 0x20 == wanted) else { return false }
    }
    return true
  }

  func afterSpaces(from start: Int) -> Int {
    var index = start
    while index < count, self[index].isSpace { index += 1 }
    return index
  }

  /// Whether a word can start at `offset`: nothing that belongs to it is in front.
  func startsWord(at offset: Int) -> Bool {
    offset == 0 || !self[offset - 1].isWordPart
  }

  /// The offset after `<name` when that tag opens at `open`.
  func tagName(_ name: StaticString, at open: Int) -> Int? {
    let end = open + 1 + name.utf8CodeUnitCount
    guard has(name, at: open + 1), end == count || !self[end].isWordPart else { return nil }
    return end
  }

  /// The first `<name` at or after `start`: where it opens and where its name ends.
  func nextTag(_ name: StaticString, from start: Int) -> (open: Int, nameEnd: Int)? {
    var index = start
    while let open = next(UInt8(ascii: "<"), from: index) {
      if let nameEnd = tagName(name, at: open) { return (open, nameEnd) }
      index = open + 1
    }
    return nil
  }

  /// The value of the first attribute `name` in a tag, without quotes. The search ends at
  /// `limit`, the tag's `>`; a value that is empty does not count.
  func attribute(_ name: StaticString, from start: Int, to limit: Int) -> Range<Int>? {
    var index = start
    while index < limit {
      defer { index += 1 }
      guard has(name, at: index), startsWord(at: index) else { continue }
      let sign = afterSpaces(from: index + name.utf8CodeUnitCount)
      guard sign < limit, self[sign] == UInt8(ascii: "=") else { continue }
      var first = afterSpaces(from: sign + 1)
      if first < limit, self[first].isQuote { first += 1 }
      var last = first
      while last < limit, !self[last].isQuote, !self[last].isSpace { last += 1 }
      if last > first { return first..<last }
    }
    return nil
  }

  func text(_ range: Range<Int>) -> String {
    String(decoding: HTMLBytes(rebasing: self[range]), as: UTF8.self)
  }

  /// The content of the first `<name …>…</name>`.
  func firstElement(_ name: StaticString) -> Range<Int>? {
    guard let tag = nextTag(name, from: 0), let close = next(UInt8(ascii: ">"), from: tag.nameEnd)
    else { return nil }
    var index = close + 1
    while let open = next(UInt8(ascii: "<"), from: index) {
      if endTag(name, at: open) != nil { return (close + 1)..<open }
      index = open + 1
    }
    return nil
  }

  /// The offset after `</name>` when it is at `open`; spaces may precede the `>`.
  func endTag(_ name: StaticString, at open: Int) -> Int? {
    guard open + 1 < count, self[open + 1] == UInt8(ascii: "/"), has(name, at: open + 2) else {
      return nil
    }
    let close = afterSpaces(from: open + 2 + name.utf8CodeUnitCount)
    return close < count && self[close] == UInt8(ascii: ">") ? close + 1 : nil
  }

  /// Where a document starts: `<!doctype html` or `<html` with a space or `>`.
  func documentStart(from start: Int = 0) -> Int? {
    var index = start
    while let open = next(UInt8(ascii: "<"), from: index) {
      if has("html", at: open + 1), open + 5 < count,
        self[open + 5].isSpace || self[open + 5] == UInt8(ascii: ">")
      {
        return open
      }
      if has("!doctype", at: open + 1) {
        let name = afterSpaces(from: open + 9)
        if name > open + 9, has("html", at: name) { return open }
      }
      index = open + 1
    }
    return nil
  }
}
