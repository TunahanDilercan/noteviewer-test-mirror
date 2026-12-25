import Foundation

/// A resource a note references but does not contain.
public struct ExternalDependency: Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case script, stylesheet, font, image, media, frame, other
  }

  /// The reference as written (protocol-relative URLs get `https:`).
  public let url: String
  /// Host for remote URLs; `nil` for relative paths (files missing from a single-file note).
  public let host: String?
  public let kind: Kind
  public let library: KnownLibrary?

  /// Remote (needs the network) vs. relative (a file that was not shared along).
  public var isRemote: Bool { host != nil }
}

/// Libraries AI tools commonly pull from CDNs. Drives the "this note needs…" hint and
/// which libraries to bundle offline later (docs/12 step 3.2).
public enum KnownLibrary: String, CaseIterable, Sendable {
  case katex, mathjax, tailwind, chartjs, mermaid, highlightjs, prism, fontAwesome
  case googleFonts, bootstrap, plotly, threejs, d3, alpinejs, babel, react, vue

  /// Lower-cased URL fragments identifying the library. Checked in declaration order.
  var urlMarkers: [String] {
    switch self {
    case .katex: ["katex"]
    case .mathjax: ["mathjax"]
    case .tailwind: ["tailwindcss", "cdn.tailwindcss.com"]
    case .chartjs: ["chart.js", "chart.umd", "chartjs"]
    case .mermaid: ["mermaid"]
    case .highlightjs: ["highlight.js", "highlightjs", "/hljs"]
    case .prism: ["prismjs", "prism.min", "/prism"]
    case .fontAwesome: ["font-awesome", "fontawesome"]
    case .googleFonts: ["fonts.googleapis.com", "fonts.gstatic.com"]
    case .bootstrap: ["bootstrap"]
    case .plotly: ["plotly"]
    case .threejs: ["three.min.js", "three.module", "/three@", "npm/three"]
    case .d3: ["/d3@", "/d3.v", "d3.min.js", "npm/d3"]
    case .alpinejs: ["alpinejs"]
    case .babel: ["@babel/standalone", "babel.min.js", "babel-standalone"]
    case .react: ["react@", "react.production", "react.development", "react-dom", "/react/"]
    case .vue: ["vue@", "vue.global", "/vue/"]
    }
  }

  static func detect(in url: String) -> KnownLibrary? {
    let lowered = url.lowercased()
    return allCases.first { library in library.urlMarkers.contains { lowered.contains($0) } }
  }
}

/// Online content a note cannot show (`DependencyScanner.missingContent(in:)`).
public struct MissingContent: Equatable, Sendable {
  public let libraries: Set<KnownLibrary>
  public let hasOther: Bool
}

/// Lists external resources a note references (scripts, styles, fonts, images, frames,
/// ES module imports). Inline `data:`/`blob:` and in-page anchors are not dependencies.
public enum DependencyScanner {
  public static func scan(_ html: String) -> [ExternalDependency] {
    let found = html.withHTMLBytes { html in
      tagReferences(in: html) + importReferences(in: html) + styleReferences(in: html)
        + moduleReferences(in: html)
    }
    var seen = Set<String>()
    return found.compactMap { raw, kind in
      guard let dependency = makeDependency(raw, kind: kind), seen.insert(dependency.url).inserted
      else { return nil }
      return dependency
    }
  }

  /// Whether opening the note fully would need the network.
  public static func requiresNetwork(_ dependencies: [ExternalDependency]) -> Bool {
    dependencies.contains(where: \.isRemote)
  }

  /// What a render copy still asks for: libraries the app does not carry, by name, and
  /// whether there is anything else.
  public static func missingContent(in render: String) -> MissingContent {
    let remote = scan(render).filter(\.isRemote)
    return MissingContent(
      libraries: Set(remote.compactMap(\.library)),
      hasOther: remote.contains { $0.library == nil })
  }

  // MARK: - Helpers

  private typealias Reference = (String, ExternalDependency.Kind)

  /// `src` of scripts, `href` of links, `src` of images, frames and media, in this order.
  /// Also tags written by a script count: the page will ask for them.
  private static func tagReferences(in html: HTMLBytes) -> [Reference] {
    var scripts: [Reference] = []
    var links: [Reference] = []
    var media: [Reference] = []
    // Where each kind goes on. What was searched for one tag is not searched again for a
    // tag inside it, so the time stays in proportion to the size of the page.
    var next = (script: 0, link: 0, media: 0)
    var index = 0
    while let open = html.next(UInt8(ascii: "<"), from: index) {
      index = open + 1
      if open >= next.script, let nameEnd = html.tagName("script", at: open) {
        let end = html.next(UInt8(ascii: ">"), from: nameEnd) ?? html.count
        let value = html.attribute("src", from: nameEnd, to: end)
        if let value { append(value, .script, of: html, to: &scripts) }
        next.script = value?.upperBound ?? end
      } else if open >= next.link, let nameEnd = html.tagName("link", at: open) {
        guard let end = html.next(UInt8(ascii: ">"), from: nameEnd) else {
          next.link = html.count
          continue
        }
        if let link = linkReference(in: html, from: nameEnd, to: end) { links.append(link) }
        next.link = end
      } else if open >= next.media, let (nameEnd, kind) = mediaTag(at: open, in: html) {
        let end = html.next(UInt8(ascii: ">"), from: nameEnd) ?? html.count
        let value = html.attribute("src", from: nameEnd, to: end)
        if let value { append(value, kind, of: html, to: &media) }
        next.media = value?.upperBound ?? end
      }
    }
    return scripts + links + media
  }

  /// Pictures inside the page (`data:`) can be most of it; their text is never made.
  private static func append(
    _ value: Range<Int>, _ kind: ExternalDependency.Kind, of html: HTMLBytes,
    to references: inout [Reference]
  ) {
    guard !html.has("data:", at: value.lowerBound) else { return }
    references.append((html.text(value), kind))
  }

  private static func mediaTag(
    at open: Int, in html: HTMLBytes
  ) -> (nameEnd: Int, kind: ExternalDependency.Kind)? {
    if let end = html.tagName("img", at: open) { return (end, .image) }
    for name in ["iframe", "frame", "embed"] as [StaticString] {
      if let end = html.tagName(name, at: open) { return (end, .frame) }
    }
    for name in ["video", "audio", "source"] as [StaticString] {
      if let end = html.tagName(name, at: open) { return (end, .media) }
    }
    return nil
  }

  private static func linkReference(
    in html: HTMLBytes, from start: Int, to end: Int
  ) -> Reference? {
    guard let address = html.attribute("href", from: start, to: end),
      !html.has("data:", at: address.lowerBound)
    else { return nil }
    func word(_ name: StaticString) -> String {
      html.attribute(name, from: start, to: end).map { html.text($0).lowercased() } ?? ""
    }
    let href = html.text(address)
    let rel = word("rel")
    switch rel {
    case "stylesheet": return (href, .stylesheet)
    case "preconnect", "dns-prefetch", "canonical", "alternate": return nil
    case "icon", "apple-touch-icon", "shortcut": return (href, .image)
    case "preload", "modulepreload", "prefetch":
      switch word("as") {
      case "font": return (href, .font)
      case "style": return (href, .stylesheet)
      case "script": return (href, .script)
      case "image": return (href, .image)
      default: return rel == "modulepreload" ? (href, .script) : (href, .other)
      }
    default: return (href, .other)
    }
  }

  /// `@import "…"` and `@import url(…)`.
  private static func importReferences(in html: HTMLBytes) -> [Reference] {
    var found: [Reference] = []
    var index = 0
    while let sign = html.next(UInt8(ascii: "@"), from: index) {
      index = sign + 1
      guard html.has("@import", at: sign) else { continue }
      var start = html.afterSpaces(from: sign + 7)
      guard start > sign + 7 else { continue }
      if html.has("url(", at: start) { start = html.afterSpaces(from: start + 4) }
      if start < html.count, html[start].isQuote { start += 1 }
      let end = html.addressEnd(from: start)
      if end > start { append(start..<end, .stylesheet, of: html, to: &found) }
      index = max(index, end)
    }
    return found
  }

  /// `url(https://…)` and `url(//…)` in styles: fonts and pictures.
  private static func styleReferences(in html: HTMLBytes) -> [Reference] {
    var found: [Reference] = []
    var index = 0
    while let open = html.next(UInt8(ascii: "("), from: index) {
      index = open + 1
      guard html.has("url", at: open - 3) else { continue }
      var start = html.afterSpaces(from: open + 1)
      if start < html.count, html[start].isQuote { start += 1 }
      guard let host = html.afterScheme(at: start, allowsNone: true) else { continue }
      var end = host
      while end < html.count, !html[end].isQuote, !html[end].isSpace,
        html[end] != UInt8(ascii: ")")
      { end += 1 }
      guard end > host else { continue }
      let url = html.text(start..<end)
      found.append((url, isFontFile(url) ? .font : .image))
      index = end
    }
    return found
  }

  /// `from "https://…"` and `import("https://…")` in module scripts.
  private static func moduleReferences(in html: HTMLBytes) -> [Reference] {
    var found: [Reference] = []
    var index = 0
    while let colon = html.next(UInt8(ascii: ":"), from: index) {
      index = colon + 1
      let scheme = html.has("https", at: colon - 5) ? 5 : 4
      let start = colon - scheme
      guard start > 0, html[start - 1].isQuote, html.isModuleImport(before: start - 1),
        let host = html.afterScheme(at: start, allowsNone: false)
      else { continue }
      var end = host
      while end < html.count, !html[end].isQuote { end += 1 }
      guard end > host, end < html.count else { continue }
      found.append((html.text(start..<end), .script))
      index = end
    }
    return found
  }

  private static func isFontFile(_ url: String) -> Bool {
    let path = url.lowercased().split(separator: "?").first.map(String.init) ?? ""
    return [".woff2", ".woff", ".ttf", ".otf", ".eot"].contains { path.hasSuffix($0) }
  }

  private static func makeDependency(
    _ raw: String, kind: ExternalDependency.Kind
  ) -> ExternalDependency? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let lowered = trimmed.lowercased()
    let ignoredPrefixes = ["data:", "blob:", "#", "javascript:", "mailto:", "about:", "tel:"]
    guard !trimmed.isEmpty, !ignoredPrefixes.contains(where: { lowered.hasPrefix($0) }) else {
      return nil
    }
    let url = trimmed.hasPrefix("//") ? "https:" + trimmed : trimmed
    let isRemote = url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://")
    let host = isRemote ? URLComponents(string: url)?.host : nil
    return ExternalDependency(
      url: url,
      host: isRemote ? (host ?? "") : nil,
      kind: kind,
      library: KnownLibrary.detect(in: url)
    )
  }
}

extension HTMLBytes {
  /// The end of an address in `@import`.
  fileprivate func addressEnd(from start: Int) -> Int {
    var end = start
    while end < count, !self[end].isQuote, !self[end].isSpace,
      ![UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: ";")].contains(self[end])
    { end += 1 }
    return end
  }

  /// The offset after `https://`, `http://` or, where allowed, `//`.
  fileprivate func afterScheme(at start: Int, allowsNone: Bool) -> Int? {
    if has("https://", at: start) { return start + 8 }
    if has("http://", at: start) { return start + 7 }
    return allowsNone && has("//", at: start) ? start + 2 : nil
  }

  /// Whether `from` and a space, or `import(`, stands in front of the quote at `quote`.
  fileprivate func isModuleImport(before quote: Int) -> Bool {
    func beforeSpaces(_ offset: Int) -> Int {
      var index = offset
      while index > 0, self[index - 1].isSpace { index -= 1 }
      return index
    }
    let end = beforeSpaces(quote)
    if end < quote, hasExactly("from", at: end - 4), startsWord(at: end - 4) { return true }
    guard end > 0, self[end - 1] == UInt8(ascii: "(") else { return false }
    let name = beforeSpaces(end - 1) - 6
    return hasExactly("import", at: name) && startsWord(at: name)
  }

  /// JavaScript words are written in lower case only.
  private func hasExactly(_ word: StaticString, at offset: Int) -> Bool {
    has(word, at: offset)
      && (0..<word.utf8CodeUnitCount).allSatisfy { self[offset + $0] == word.utf8Start[$0] }
  }
}
