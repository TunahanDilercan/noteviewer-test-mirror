/// The parts of a script or style address on a CDN that tell which library file it is.
struct CDNAddress {
  /// Lower-cased.
  let host: String
  /// The path after the host, without empty parts.
  let parts: [Substring]
  let query: Substring

  /// `nil` when the address names no host (`js/katex.js`, `data:…`).
  init?(_ address: String) {
    let trimmed = address.trimmingPrefix(while: \.isWhitespace)
    guard let scheme = trimmed.prefixMatch(of: /(?:https?:)?\/\//.ignoresCase()) else { return nil }
    let rest = trimmed[scheme.range.upperBound...].prefix { $0 != "#" && !$0.isWhitespace }
    let path = rest.prefix { $0 != "?" }
    let pieces = path.split(separator: "/")
    guard let host = pieces.first, !path.hasPrefix("/") else { return nil }
    self.host = host.lowercased()
    parts = Array(pieces.dropFirst())
    query = rest[path.endIndex...].dropFirst()
  }

  /// A file of an npm package, however the CDN spells it:
  /// `…/npm/chart.js@4.4.0/dist/chart.umd.js`, `…/ajax/libs/Chart.js/4.4.1/chart.umd.js`.
  struct PackageFile {
    /// As asked for (`4`, `^4.4.0`, `latest`); `nil` when the address leaves it open.
    var version: Substring?
    /// Without `dist/`; empty when the address names only the package.
    var path: String

    /// The first number of the version; `nil` for none, a tag or a word.
    var major: Int? {
      Int(version?.trimmingPrefix { "^~=v".contains($0) }.prefix(while: \.isNumber) ?? "")
    }

    /// Whether the address takes whatever is newest.
    var isOpen: Bool { version == nil || version == "latest" }
  }

  /// - Parameter scope: The part before the name, `@tailwindcss` in `@tailwindcss/browser`.
  func file(ofPackage name: String, scope: String? = nil) -> PackageFile? {
    func isPackage(_ index: Int, _ matches: (String) -> Bool) -> Bool {
      guard matches(parts[index].lowercased()) else { return false }
      return scope == nil || (index > 0 && parts[index - 1].lowercased() == scope)
    }
    // With a version first: in `gh/KaTeX/KaTeX@0.16.9` the owner has the same name.
    let found =
      parts.indices.first { isPackage($0) { $0.hasPrefix(name + "@") } }
      ?? parts.indices.first { isPackage($0) { $0 == name } }
    guard let found else { return nil }

    var version = parts[found].split(separator: "@").dropFirst().last
    var rest = parts[(found + 1)...]
    if let next = rest.first, next.first?.isNumber == true {
      version = version ?? next
      rest = rest.dropFirst()
    }
    if rest.first == "dist" { rest = rest.dropFirst() }
    // Only these hosts answer the package's own address with its script. Elsewhere
    // `…/js/chart.js` is somebody's file of that name.
    if rest.isEmpty, host != "unpkg.com", !host.hasSuffix(".jsdelivr.net") { return nil }
    return PackageFile(version: version, path: rest.joined(separator: "/"))
  }
}
