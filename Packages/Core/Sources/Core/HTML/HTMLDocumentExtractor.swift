import Foundation

/// Finds a full HTML document inside raw text (a file, or a pasted AI answer).
///
/// Port of webapp `isSiteDocument` / `extractSiteDocument`
/// (`C:\FilesHan\Note\lib\core\site\site_document.dart`).
public enum HTMLDocumentExtractor {
  /// Whether `text` starts with `<!doctype html` or `<html` (after a BOM and whitespace).
  public static func isFullDocument(_ text: String) -> Bool {
    let head = text.withoutByteOrderMark.drop(while: \.isWhitespace).prefix(16).lowercased()
    return head.hasPrefix("<!doctype html") || head.hasPrefix("<html")
  }

  /// Whether `extract(from:)` would find a document. Stops at the document marker, so it
  /// can run on every keystroke; `extract` reads the whole text.
  public static func containsDocument(_ raw: String) -> Bool {
    raw.withHTMLBytes { html in
      guard let start = html.documentStart() else { return false }
      // A lone `<html` with only white space after it is not a page yet.
      return html.afterSpaces(from: start + 5) < html.count
    }
  }

  /// The HTML document inside `raw`, or `nil` when there is none.
  ///
  /// AI answers often wrap the page in prose and a Markdown fence
  /// ("Here is your page: ```html … ``` Good luck!"). Everything before the document
  /// marker and after the last `</html>` is dropped. Without a closing tag, a trailing
  /// code fence is removed.
  public static func extract(from raw: String) -> String? {
    guard containsDocument(raw) else { return nil }
    let (document, isClosed) = raw.withHTMLBytes { html -> (String, Bool) in
      let start = html.documentStart() ?? 0
      var end: Int?
      var index = start
      while let open = html.next(UInt8(ascii: "<"), from: index) {
        end = html.endTag("html", at: open) ?? end
        index = open + 1
      }
      // Most files are the document and nothing else: no second copy of a large one.
      if start == 0, end == html.count { return (raw, true) }
      return (html.text(start..<(end ?? html.count)), end != nil)
    }
    if isClosed { return document }
    var rest = document.trimmingCharacters(in: .whitespacesAndNewlines)
    if rest.hasSuffix("```") { rest.removeLast(3) }
    return rest.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
