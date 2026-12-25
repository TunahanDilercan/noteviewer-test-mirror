import Foundation

/// Minimal HTML character reference decoder for titles, previews and search text.
///
/// Handles numeric references (`&#39;`, `&#x1F600;`) and the named references AI-made
/// notes actually use. Unknown references are left untouched.
enum HTMLEntities {
  static func decode(_ text: String) -> String {
    guard text.contains("&") else { return text }
    let reference = /&(#[0-9]{1,7}|#[xX][0-9A-Fa-f]{1,6}|[A-Za-z][A-Za-z0-9]{1,9});/
    return text.replacing(reference) { match in
      replacement(for: match.output.1) ?? String(match.output.0)
    }
  }

  private static func replacement(for body: Substring) -> String? {
    guard body.hasPrefix("#") else { return named[String(body)] ?? accented(body) }
    let digits = body.dropFirst()
    let value: UInt32?
    if digits.first == "x" || digits.first == "X" {
      value = UInt32(digits.dropFirst(), radix: 16)
    } else {
      value = UInt32(digits)
    }
    guard let value, let scalar = Unicode.Scalar(value) else { return nil }
    return String(Character(scalar))
  }

  /// `&uuml;`, `&ccedil;`, `&scaron;`…: a letter and the name of its accent.
  private static func accented(_ body: Substring) -> String? {
    guard let letter = body.first, let accent = accents[String(body.dropFirst())] else {
      return nil
    }
    // `&sdot;`, `&odot;` and `&tdot;` are signs, not letters with a dot.
    if accent == "\u{307}", !"cegizCEGIZ".contains(letter) { return nil }
    let composed = "\(letter)\(accent)".precomposedStringWithCanonicalMapping
    return composed.unicodeScalars.count == 1 ? composed : nil
  }

  private static let accents: [String: String] = [
    "grave": "\u{300}", "acute": "\u{301}", "circ": "\u{302}", "tilde": "\u{303}",
    "macr": "\u{304}", "breve": "\u{306}", "dot": "\u{307}", "uml": "\u{308}",
    "ring": "\u{30A}", "dblac": "\u{30B}", "caron": "\u{30C}", "cedil": "\u{327}",
    "ogon": "\u{328}",
  ]

  private static let named: [String: String] = [
    "szlig": "\u{DF}", "oslash": "\u{F8}", "Oslash": "\u{D8}", "aelig": "\u{E6}",
    "AElig": "\u{C6}", "oelig": "\u{153}", "OElig": "\u{152}", "inodot": "\u{131}",
    "lstrok": "\u{142}", "Lstrok": "\u{141}", "iquest": "\u{BF}", "iexcl": "\u{A1}",
    "shy": "\u{AD}", "euro": "\u{20AC}", "sect": "\u{A7}", "bdquo": "\u{201E}",
    "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
    "ndash": "\u{2013}", "mdash": "\u{2014}", "hellip": "\u{2026}", "bull": "\u{2022}",
    "middot": "\u{00B7}", "sdot": "\u{22C5}", "odot": "\u{2299}", "lsquo": "\u{2018}",
    "rsquo": "\u{2019}", "ldquo": "\u{201C}",
    "rdquo": "\u{201D}", "laquo": "\u{00AB}", "raquo": "\u{00BB}", "copy": "\u{00A9}",
    "reg": "\u{00AE}", "trade": "\u{2122}", "deg": "\u{00B0}", "times": "\u{00D7}",
    "divide": "\u{00F7}", "plusmn": "\u{00B1}", "minus": "\u{2212}", "le": "\u{2264}",
    "ge": "\u{2265}", "ne": "\u{2260}", "rarr": "\u{2192}", "larr": "\u{2190}",
    "harr": "\u{2194}", "uarr": "\u{2191}", "darr": "\u{2193}", "check": "\u{2713}",
    "alpha": "\u{03B1}", "beta": "\u{03B2}", "gamma": "\u{03B3}", "delta": "\u{03B4}",
    "pi": "\u{03C0}", "sigma": "\u{03C3}", "lambda": "\u{03BB}", "mu": "\u{03BC}",
    "theta": "\u{03B8}", "omega": "\u{03C9}", "Delta": "\u{0394}", "Sigma": "\u{03A3}",
    "Omega": "\u{03A9}", "infin": "\u{221E}", "radic": "\u{221A}", "sum": "\u{2211}",
    "int": "\u{222B}", "asymp": "\u{2248}", "sup2": "\u{00B2}", "sup3": "\u{00B3}",
    "frac12": "\u{00BD}", "frac14": "\u{00BC}", "frac34": "\u{00BE}",
  ]
}
