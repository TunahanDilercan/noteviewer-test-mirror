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
    var found: [(String, ExternalDependency.Kind)] = []

    for match in html.matches(of: /<script\b[^>]*?\bsrc\s*=\s*["']?(?<url>[^"'\s>]+)/.ignoresCase())
    {
      found.append((String(match.output.url), .script))
    }
    for match in html.matches(of: /<link\b[^>]*>/.ignoresCase()) {
      if let entry = linkDependency(String(match.output)) { found.append(entry) }
    }
    let media =
      /<(?<tag>img|iframe|frame|video|audio|source|embed)\b[^>]*?\bsrc\s*=\s*["']?(?<url>[^"'\s>]+)/
    for match in html.matches(of: media.ignoresCase()) {
      found.append((String(match.output.url), mediaKind(String(match.output.tag))))
    }
    for match in html.matches(of: /@import\s+(?:url\(\s*)?["']?(?<url>[^"'()\s;]+)/.ignoresCase()) {
      found.append((String(match.output.url), .stylesheet))
    }
    for match in html.matches(of: /url\(\s*["']?(?<url>(?:https?:)?\/\/[^"')\s]+)/.ignoresCase()) {
      let url = String(match.output.url)
      found.append((url, isFontFile(url) ? .font : .image))
    }
    let moduleImport = /\b(?:from\s+|import\s*\(\s*)["'](?<url>https?:\/\/[^"']+)["']/
    for match in html.matches(of: moduleImport) {
      found.append((String(match.output.url), .script))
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

  private static func linkDependency(_ tag: String) -> (String, ExternalDependency.Kind)? {
    guard let href = attribute("href", in: tag) else { return nil }
    let rel = (attribute("rel", in: tag) ?? "").lowercased()
    let resourceType = (attribute("as", in: tag) ?? "").lowercased()
    switch rel {
    case "stylesheet": return (href, .stylesheet)
    case "preconnect", "dns-prefetch", "canonical", "alternate": return nil
    case "icon", "apple-touch-icon", "shortcut": return (href, .image)
    case "preload", "modulepreload", "prefetch":
      switch resourceType {
      case "font": return (href, .font)
      case "style": return (href, .stylesheet)
      case "script": return (href, .script)
      case "image": return (href, .image)
      default: return rel == "modulepreload" ? (href, .script) : (href, .other)
      }
    default: return (href, .other)
    }
  }

  private static func attribute(_ name: String, in tag: String) -> String? {
    guard
      let regex = try? Regex("\\b\(name)\\s*=\\s*[\"']?([^\"'\\s>]+)").ignoresCase(),
      let match = tag.firstMatch(of: regex),
      let value = match.output[1].substring
    else { return nil }
    return String(value)
  }

  private static func mediaKind(_ tag: String) -> ExternalDependency.Kind {
    switch tag.lowercased() {
    case "img": .image
    case "iframe", "frame", "embed": .frame
    default: .media
    }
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
