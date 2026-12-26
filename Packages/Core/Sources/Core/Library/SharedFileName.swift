import Foundation

/// The name a note's file goes out under: readable, and accepted by iOS, Android and Windows,
/// where a friend may open it.
public enum SharedFileName {
  /// File systems take 255 bytes. Room is left for "(with handwriting)", 62 bytes in Nepali,
  /// for the ending and for the " (2)" that the receiving side adds. A Japanese or Hindi
  /// title needs three bytes for a letter.
  static let maxBytes = 180

  /// `name` with `.html`, unless it ends in `.html` or `.htm` already.
  public static func html(_ name: String?, title: String) -> String {
    let parts = parts(name, title: title)
    return parts.base + parts.ending
  }

  /// The same name for the PDF made from the note.
  public static func pdf(_ name: String?, title: String) -> String {
    base(name, title: title) + ".pdf"
  }

  /// The PDF's name from a translated phrase around `base`. The system puts invisible marks
  /// around a name that is written in the other direction; they do not belong in a file name.
  public static func pdf(phrase: String) -> String {
    cleaned(phrase) + ".pdf"
  }

  /// The same name without an ending.
  public static func base(_ name: String?, title: String) -> String {
    parts(name, title: title).base
  }

  private static func parts(_ name: String?, title: String) -> (base: String, ending: String) {
    var received = cleaned(name ?? "")
    var ending = ".html"
    let lowered = received.lowercased()
    if let own = [".html", ".htm"].first(where: lowered.hasSuffix) {
      ending = String(received.suffix(own.count))
      received.removeLast(own.count)
    }
    if let base = usable(received) { return (base, ending) }
    return (usable(cleaned(title)) ?? "note", ".html")
  }

  /// One line without characters that are special in a path. Looks at single code points:
  /// a slash with an accent on it is another letter to Swift, but still a slash in a path.
  private static func cleaned(_ name: String) -> String {
    var result = String.UnicodeScalarView()
    for scalar in name.unicodeScalars {
      switch scalar {
      case "\n", "\r", "\t", "\u{85}", "\u{2028}", "\u{2029}": result.append(" ")
      case "/", ":", "\\", "?", "%", "*", "|", "\"", "<", ">": result.append("-")
      // Marks that turn the text around ("gpj.html" is read as "lmth.jpg").
      case "\u{202A}"..."\u{202E}", "\u{2066}"..."\u{2069}": continue
      case _ where scalar.properties.generalCategory == .control: continue
      default: result.append(scalar)
      }
    }
    return String(result).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Not hidden (a dot first), not ending in a dot or space (Windows drops them), short
  /// enough, never cut inside a letter. Nil when nothing is left.
  private static func usable(_ name: String) -> String? {
    let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))
    var rest = name.trimmingCharacters(in: edges)
    while rest.utf8.count > maxBytes { rest.removeLast() }
    rest = rest.trimmingCharacters(in: edges)
    return rest.isEmpty ? nil : rest
  }
}
