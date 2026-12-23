extension String {
  /// The string without a leading byte order mark (U+FEFF).
  var withoutByteOrderMark: String {
    hasPrefix("\u{FEFF}") ? String(dropFirst()) : self
  }

  /// Runs of whitespace (including non-breaking spaces and newlines) collapsed to one space,
  /// with leading and trailing whitespace removed.
  var collapsingWhitespace: String {
    split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// The string with every HTML tag replaced by a space.
  var strippingTags: String {
    replacing(/<[^>]*>/, with: " ")
  }

  /// The string with complete `<tag …>…</tag>` elements removed (case-insensitive).
  func removingElements(_ tags: [String]) -> String {
    var result = self
    for tag in tags {
      guard
        let regex = try? Regex("<\(tag)\\b[^>]*>.*?</\(tag)\\s*>")
          .ignoresCase()
          .dotMatchesNewlines()
      else { continue }
      result = result.replacing(regex, with: " ")
    }
    return result
  }

  /// The inner text of the first `<tag>` element, tags stripped, entities decoded,
  /// whitespace collapsed. `nil` when the element is missing or empty.
  func firstElementText(_ tag: String) -> String? {
    guard
      let regex = try? Regex("<\(tag)\\b[^>]*>(.*?)</\(tag)\\s*>")
        .ignoresCase()
        .dotMatchesNewlines(),
      let match = firstMatch(of: regex),
      let inner = match.output[1].substring
    else { return nil }
    let text = HTMLEntities.decode(String(inner).strippingTags).collapsingWhitespace
    return text.isEmpty ? nil : text
  }
}
