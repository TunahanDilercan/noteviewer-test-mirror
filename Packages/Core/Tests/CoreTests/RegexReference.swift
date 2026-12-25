import Foundation

@testable import Core

/// How pages were read before `HTMLBytes`: short and plain, but far too slow for a large
/// note. The tests compare the two on many pages (`HTMLBytesTests`). Two mistakes are put
/// right here: an empty `@import url(` gave a file named "url", and the second `name` of a
/// `<meta>` counted, where browsers take the first.
enum RegexReference {
  static func addresses(_ html: String) -> [String] {
    var found: [String] = []
    for match in html.matches(of: /<script\b[^>]*?\bsrc\s*=\s*["']?([^"'\s>]+)/.asInHTML()) {
      found.append(String(match.output.1))
    }
    for match in html.matches(of: /<link\b[^>]*>/.asInHTML()) {
      let tag = String(match.output)
      guard let href = tag.firstMatch(of: /\bhref\s*=\s*["']?([^"'\s>]+)/.asInHTML()) else {
        continue
      }
      let rel = tag.firstMatch(of: /\brel\s*=\s*["']?([^"'\s>]+)/.asInHTML())
      let isHint = ["preconnect", "dns-prefetch", "canonical", "alternate"]
        .contains(rel.map { $0.output.1.lowercased() } ?? "")
      if !isHint { found.append(String(href.output.1)) }
    }
    let media =
      /<(?:img|iframe|frame|video|audio|source|embed)\b[^>]*?\bsrc\s*=\s*["']?([^"'\s>]+)/
    for match in html.matches(of: media.asInHTML()) { found.append(String(match.output.1)) }
    let sheet = /@import\s+(?:url\(\s*|(?!url\())["']?([^"'()\s;]+)/
    for match in html.matches(of: sheet.asInHTML()) {
      found.append(String(match.output.1))
    }
    for match in html.matches(of: /url\(\s*["']?((?:https?:)?\/\/[^"')\s]+)/.asInHTML()) {
      found.append(String(match.output.1))
    }
    let module = /\b(?:from\s+|import\s*\(\s*)["'](https?:\/\/[^"']+)["']/
    for match in html.matches(of: module.wordBoundaryKind(.simple)) {
      found.append(String(match.output.1))
    }
    var seen = Set<String>()
    return found.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.lowercased().hasPrefix("data:") }
      .map { $0.hasPrefix("//") ? "https:" + $0 : $0 }
      .filter { seen.insert($0).inserted }
  }

  static func extract(_ raw: String) -> String? {
    let text = raw.withoutByteOrderMark.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let start = text.firstMatch(of: /<!doctype\s+html|<html[\s>]/.asInHTML()) else {
      return nil
    }
    var document = String(text[start.range.lowerBound...])
    if let end = Array(document.ranges(of: /<\/html\s*>/.asInHTML())).last {
      document = String(document[..<end.upperBound])
    } else {
      document = document.replacing(/\s*```\s*$/, with: "")
    }
    return document.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  static func elementText(_ tag: String, in html: String) -> String? {
    guard
      let regex = try? Regex("<\(tag)\\b[^>]*>(.*?)</\(tag)\\s*>")
        .asInHTML().dotMatchesNewlines(),
      let inner = html.firstMatch(of: regex)?.output[1].substring
    else { return nil }
    let text = HTMLEntities.decode(String(inner).strippingTags).collapsingWhitespace
    return text.isEmpty ? nil : text
  }

  static func language(_ html: String) -> String? {
    let pattern = /<html\b[^>]*?\blang\s*=\s*["']?([A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*)/
    return html.firstMatch(of: pattern.asInHTML()).map { String($0.output.1) }
  }

  static func hasViewport(_ html: String) -> Bool {
    html.matches(of: /<meta\b[^>]*?\bname\s*=\s*["']?([^"'\s>]+)/.asInHTML())
      .contains { $0.output.1.lowercased().hasPrefix("viewport") }
  }

  static func doctypeEnd(_ html: String) -> Int {
    html.firstMatch(of: /^\s*<!doctype[^>]*>/.asInHTML())
      .map { html[..<$0.range.upperBound].utf8.count } ?? 0
  }
}

extension Regex {
  /// Any case, and a word ends where its letters do: the default rule finds no end in
  /// `link'a` and one inside `日本name`.
  fileprivate func asInHTML() -> Regex<Output> {
    ignoresCase().wordBoundaryKind(.simple)
  }
}
