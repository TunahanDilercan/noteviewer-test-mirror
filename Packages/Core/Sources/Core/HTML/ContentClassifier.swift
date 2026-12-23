import Foundation

/// What a piece of incoming text looks like. Drives import decisions and error hints.
public enum ContentKind: Equatable, Sendable {
  /// A full HTML document (possibly wrapped in an AI answer). Importable.
  case htmlDocument
  /// HTML elements without `<html>`/`<!doctype>`. Hint: ask for a complete file.
  case htmlFragment
  /// React/JSX source (e.g. a Claude artifact's code). Hint: ask for single-file HTML.
  case jsxSource
  /// Markdown text. Becomes importable through templates in Faz 4.
  case markdown
  /// Plain text.
  case plainText
  /// Empty or whitespace only.
  case empty
}

/// Classifies incoming text without a full parser. Order matters: documents first,
/// then JSX (which also contains tags), then fragments, then Markdown.
public enum ContentClassifier {
  public static func classify(_ text: String) -> ContentKind {
    let trimmed = text.withoutByteOrderMark.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return .empty }
    if HTMLDocumentExtractor.extract(from: trimmed) != nil { return .htmlDocument }
    if looksLikeJSX(trimmed) { return .jsxSource }
    if looksLikeHTMLFragment(trimmed) { return .htmlFragment }
    if looksLikeMarkdown(trimmed) { return .markdown }
    return .plainText
  }

  private static func looksLikeJSX(_ text: String) -> Bool {
    let markers = [
      "import React", "from 'react'", "from \"react\"", "useState(", "useEffect(",
      "className=", "export default function",
    ]
    return markers.contains { text.contains($0) }
  }

  private static func looksLikeHTMLFragment(_ text: String) -> Bool {
    let tag =
      /<(?:div|p|h[1-6]|table|ul|ol|li|section|article|main|button|span|img|form|style|script)\b[^>]*>/
      .ignoresCase()
    return text.contains(tag)
  }

  private static func looksLikeMarkdown(_ text: String) -> Bool {
    var listItems = 0
    for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
      let line = rawLine.drop(while: \.isWhitespace)
      if line.firstMatch(of: /^#{1,6}\s/) != nil || line.hasPrefix("```")
        || line.contains("|---") || line.contains("| ---")
      {
        return true
      }
      if line.hasPrefix("- ") || line.hasPrefix("* ") || line.firstMatch(of: /^\d+\.\s/) != nil {
        listItems += 1
      }
    }
    return listItems >= 2
  }
}
