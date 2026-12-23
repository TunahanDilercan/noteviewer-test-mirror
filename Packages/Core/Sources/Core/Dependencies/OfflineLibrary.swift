/// Libraries the app carries, so a note that loads them from a CDN works without the
/// network (docs/09 §5.4, docs/12 step 3.2). Only the render copy is changed; the
/// original keeps its CDN address and still works in the browser it is sent to.
///
/// KaTeX is the only one: formulas in study notes. One fixed version stands in for
/// every version a note may ask for (see `OfflineLibraries/katex/README.md`).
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
    let source = Array(html.utf8)
    guard source.offset(before: "katex", from: 0) < source.count else { return html }
    var result: [UInt8] = []
    var copied = 0
    for tag in StartTag.scan(source) {
      guard let address = tag.attribute(tag.name == "script" ? "src" : "href"),
        ["script", "link"].contains(tag.name), let value = address.value,
        let path = localPath(for: String(decoding: source[value], as: UTF8.self))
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
    let trimmed = address.trimmingPrefix(while: \.isWhitespace)
    guard let scheme = trimmed.prefixMatch(of: /(?:https?:)?\/\//.ignoresCase()) else { return nil }
    let path = trimmed[scheme.range.upperBound...].prefix { !"?#".contains($0) && !$0.isWhitespace }
    var parts = path.split(separator: "/").dropFirst()
    guard
      let library = parts.lastIndex(where: {
        $0.lowercased() == "katex" || $0.lowercased().hasPrefix("katex@")
      })
    else { return nil }
    parts = parts[(library + 1)...]
    if parts.first?.first?.isNumber == true { parts = parts.dropFirst() }
    if parts.first == "dist" { parts = parts.dropFirst() }
    var name = "katex/" + parts.joined(separator: "/")
    // The readable and the minified file do the same.
    for kind in [".js", ".css"] where name.hasSuffix(kind) && !name.hasSuffix(".min" + kind) {
      name = name.dropLast(kind.count) + ".min" + kind
    }
    return fileNames.contains(name) ? root + name : nil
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
    return Set(files.map { "katex/" + $0 })
  }()
}
