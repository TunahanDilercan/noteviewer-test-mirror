import Foundation

/// A link to one shared note on the app's own site, such as `https://www.example.com/n/heart/`.
/// A browser shows a page there; the note itself lies beside it.
public struct SharedNoteLink: Equatable, Sendable {
  public let code: String
  public let file: URL

  /// Nil for every other address: another host or path, a login or a port in it, or a code
  /// with signs that could lead somewhere else.
  public init?(_ url: URL, host: String, path: String) {
    guard !host.isEmpty, path.hasPrefix("/"), path.hasSuffix("/"),
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
      parts.scheme?.lowercased() == "https", parts.host?.lowercased() == host.lowercased(),
      parts.port == nil, parts.user == nil, parts.password == nil,
      parts.percentEncodedPath.hasPrefix(path)
    else { return nil }
    var code = parts.percentEncodedPath.dropFirst(path.count)
    if code.last == "/" { code.removeLast() }
    guard (1...64).contains(code.utf8.count), code.utf8.allSatisfy(Self.isAllowed),
      let file = URL(string: "https://\(host)\(path)\(code)/note.html")
    else { return nil }
    self.code = String(code)
    self.file = file
  }

  private static func isAllowed(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
      UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
      true
    default: false
    }
  }
}
