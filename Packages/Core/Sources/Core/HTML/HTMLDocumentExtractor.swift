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
    raw.firstMatch(of: /<!doctype\s+html|<html(?:>|\s+\S)/.ignoresCase()) != nil
  }

  /// The HTML document inside `raw`, or `nil` when there is none.
  ///
  /// AI answers often wrap the page in prose and a Markdown fence
  /// ("Here is your page: ```html … ``` Good luck!"). Everything before the document
  /// marker and after the last `</html>` is dropped. Without a closing tag, a trailing
  /// code fence is removed.
  public static func extract(from raw: String) -> String? {
    let text = raw.withoutByteOrderMark.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty,
      let start = text.firstMatch(of: /<!doctype\s+html|<html[\s>]/.ignoresCase())
    else { return nil }

    var document = String(text[start.range.lowerBound...])
    if let end = Array(document.ranges(of: /<\/html\s*>/.ignoresCase())).last {
      document = String(document[..<end.upperBound])
    } else {
      document = document.replacing(/\s*```\s*$/, with: "")
    }
    return document.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
