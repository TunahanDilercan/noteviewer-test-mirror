/// Reads metadata from an HTML document: title, language, viewport, searchable text.
///
/// Regex-based on purpose: Core must build on Linux/Windows without dependencies, and
/// these values only feed the library UI and search, never rendering.
public enum DocumentInspector {
  /// Titles longer than this are clipped (library rows, share sheet).
  public static let maxTitleLength = 120

  /// Elements whose content is never visible text.
  static let invisibleElements = ["head", "script", "style", "noscript", "template", "svg"]

  /// The note title: `<title>`, then the first `<h1>`, then a cleaned file name.
  public static func title(of html: String, fallbackFilename: String? = nil) -> String? {
    if let title = html.firstElementText("title") ?? html.firstElementText("h1") {
      return String(title.prefix(maxTitleLength))
    }
    return fallbackFilename.flatMap(cleanedFilename)
  }

  /// The document language from `<html lang="…">`, e.g. `tr` or `pt-BR`.
  public static func language(of html: String) -> String? {
    let value = html.withHTMLBytes { html -> String? in
      var index = 0
      while let tag = html.nextTag("html", from: index) {
        let end = html.next(UInt8(ascii: ">"), from: tag.nameEnd) ?? html.count
        if let value = html.attribute("lang", from: tag.nameEnd, to: end) {
          return html.text(value)
        }
        index = end
      }
      return nil
    }
    return value?.prefixMatch(of: /[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*/).map { String($0.output) }
  }

  /// Whether the document declares a viewport meta tag.
  public static func hasViewport(_ html: String) -> Bool {
    html.withHTMLBytes { html in
      var index = 0
      while let tag = html.nextTag("meta", from: index) {
        let end = html.next(UInt8(ascii: ">"), from: tag.nameEnd) ?? html.count
        let name = html.attribute("name", from: tag.nameEnd, to: end)
        if let name, html.has("viewport", at: name.lowerBound) { return true }
        index = name?.upperBound ?? end
      }
      return false
    }
  }

  /// Visible text for search and previews: no head, scripts, styles, SVG or comments;
  /// entities decoded; whitespace collapsed.
  public static func visibleText(of html: String) -> String {
    let withoutComments = html.replacing(/<!--.*?-->/.dotMatchesNewlines(), with: " ")
    let body = withoutComments.removingElements(invisibleElements)
    return HTMLEntities.decode(body.strippingTags).collapsingWhitespace
  }

  /// "mitoz-testi_v2.html" → "mitoz testi v2".
  static func cleanedFilename(_ name: String) -> String? {
    var base = Substring(name)
    if let dot = base.lastIndex(of: "."), dot != base.startIndex {
      base = base[..<dot]
    }
    let cleaned = String(base).replacing(/[-_]+/, with: " ").collapsingWhitespace
    return cleaned.isEmpty ? nil : String(cleaned.prefix(maxTitleLength))
  }
}
