/// Libraries the app carries, so a note that loads them from a CDN works without the
/// network (docs/09 §5.4, docs/12 step 3.2). Only the render copy is changed; the
/// original keeps its CDN address and still works in the browser it is sent to.
///
/// KaTeX (formulas), Chart.js (charts) and Tailwind (the whole look of a page): without
/// them an AI-made note loses content or falls apart. One fixed version stands in for the
/// versions it can draw; the README beside each library says which and why.
public enum OfflineLibrary {
  /// Bundled files live under this path on every note's own origin.
  static let root = "/_lib/"

  /// The bundled file a path on a note's origin (`/_lib/katex/katex.min.js`) names,
  /// relative to the library folder. `nil` for every other path.
  public static func file(atPath path: String) -> (name: String, contentType: String)? {
    guard path.hasPrefix(root) else { return nil }
    let name = String(path.dropFirst(root.count))
    guard fileNames.contains(name) else { return nil }
    let contentType =
      if name.hasSuffix(".js") { "text/javascript; charset=utf-8" } else if name.hasSuffix(".css") {
        "text/css; charset=utf-8"
      } else { "font/woff2" }
    return (name, contentType)
  }

  /// Points the document's `<script src>` and `<link href>` tags for a carried library
  /// at the bundled files. Everything else stays byte for byte.
  static func localize(_ html: String) -> String {
    // Most notes load none of them and are not read tag by tag.
    let isMentioned = html.withHTMLBytes { html in
      html.indices.contains { index in
        switch html[index] | 0x20 {
        case UInt8(ascii: "k"): html.has("katex", at: index)
        case UInt8(ascii: "c"): html.has("chart.js", at: index)
        case UInt8(ascii: "t"): html.has("tailwindcss", at: index)
        default: false
        }
      }
    }
    guard isMentioned else { return html }
    let source = Array(html.utf8)
    var result: [UInt8] = []
    var copied = 0
    for tag in StartTag.scan(source) {
      guard let address = tag.attribute(tag.name == "script" ? "src" : "href"),
        ["script", "link"].contains(tag.name), let value = address.value,
        let path = localPath(for: String(decoding: source[value], as: UTF8.self)),
        path.hasSuffix(".js") ? tag.loadsScript(in: source) : true
      else { continue }
      // `integrity` is the checksum of the CDN's file and would block ours;
      // `crossorigin` has no meaning on the note's own origin.
      let edits = tag.attributes.filter {
        $0.range == address.range || $0.name == "integrity" || $0.name == "crossorigin"
      }
      for attribute in edits {
        result += source[copied..<attribute.range.lowerBound]
        if attribute.range == address.range { result += "\(address.name)=\"\(path)\"".utf8 }
        copied = attribute.range.upperBound
      }
    }
    guard copied > 0 else { return html }
    return String(decoding: result + source[copied...], as: UTF8.self)
  }

  /// The bundled file that stands in for a CDN address; `nil` when there is none.
  /// Hosts differ (jsDelivr, unpkg, cdnjs and its mirrors), the end of the path does
  /// not: `…/katex@0.16.11/dist/katex.min.js`, `…/KaTeX/0.16.9/katex.min.js`.
  static func localPath(for address: String) -> String? {
    guard let address = CDNAddress(address),
      let name = katex(address) ?? chartJS(address) ?? tailwind(address),
      fileNames.contains(name)
    else { return nil }
    return root + name
  }

  private static func katex(_ address: CDNAddress) -> String? {
    guard let file = address.file(ofPackage: "katex") else { return nil }
    var name = "katex/" + file.path
    // The readable and the minified file do the same.
    for kind in [".js", ".css"] where name.hasSuffix(kind) && !name.hasSuffix(".min" + kind) {
      name = name.dropLast(kind.count) + ".min" + kind
    }
    return name
  }

  /// Versions 3 and 4 only: 2 writes its options differently and would draw a wrong chart.
  private static func chartJS(_ address: CDNAddress) -> String? {
    guard let file = address.file(ofPackage: "chart.js"),
      file.isOpen || [3, 4].contains(file.major),
      // Every name one of the two gave its browser build. `+esm` and `chart.esm.js` are
      // modules and need another file.
      ["", "chart.js", "chart.min.js", "chart.umd.js", "chart.umd.min.js"]
        .contains(file.path.lowercased())
    else { return nil }
    return "chartjs/chart.umd.min.js"
  }

  /// The builds that make the styles in the page. The finished style sheets of version 2
  /// (`tailwind.min.css`) are something else.
  private static func tailwind(_ address: CDNAddress) -> String? {
    if address.host == "cdn.tailwindcss.com" {
      let isVersion3 = address.parts.isEmpty || address.parts[0].split(separator: ".").first == "3"
      guard isVersion3, address.parts.count < 2 else { return nil }
      let hasPlugins = address.query.contains(/(?:^|&)plugins=[^&]/)
      return hasPlugins ? "tailwindcss/play-3-plugins.js" : "tailwindcss/play-3.js"
    }
    guard let file = address.file(ofPackage: "browser", scope: "@tailwindcss"),
      file.isOpen || file.major == 4,
      ["", "index.global.js", "index.global.min.js"].contains(file.path)
    else { return nil }
    return "tailwindcss/browser-4.js"
  }

  /// The bundled files (ReaderKit's `OfflineLibraries` folder; a test compares them).
  static let fileNames: Set<String> = {
    let fonts = [
      "AMS-Regular", "Caligraphic-Bold", "Caligraphic-Regular", "Fraktur-Bold",
      "Fraktur-Regular", "Main-Bold", "Main-BoldItalic", "Main-Italic", "Main-Regular",
      "Math-BoldItalic", "Math-Italic", "SansSerif-Bold", "SansSerif-Italic",
      "SansSerif-Regular", "Script-Regular", "Size1-Regular", "Size2-Regular",
      "Size3-Regular", "Size4-Regular", "Typewriter-Regular",
    ]
    let files =
      ["katex.min.js", "katex.min.css", "contrib/auto-render.min.js", "contrib/mhchem.min.js"]
      + fonts.map { "fonts/KaTeX_\($0).woff2" }
    return Set(
      files.map { "katex/" + $0 } + [
        "chartjs/chart.umd.min.js", "tailwindcss/play-3.js", "tailwindcss/play-3-plugins.js",
        "tailwindcss/browser-4.js",
      ])
  }()
}

extension StartTag {
  /// Whether the tag's address is used as a script. `<link rel="preconnect">` to a script's
  /// host is not, and a style sheet link would read the script as styles.
  fileprivate func loadsScript(in source: [UInt8]) -> Bool {
    guard name == "link" else { return true }
    guard let rel = attribute("rel")?.value else { return false }
    return String(decoding: source[rel], as: UTF8.self).lowercased().contains("preload")
  }
}
