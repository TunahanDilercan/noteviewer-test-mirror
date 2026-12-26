import Foundation

/// Text decoded from raw file bytes, with how the encoding was determined.
public struct DecodedDocument: Equatable, Sendable {
  public enum Source: Equatable, Sendable {
    /// A UTF-8 / UTF-16 byte order mark.
    case byteOrderMark
    /// `<meta charset>` or `http-equiv="Content-Type"` in the first 1024 bytes.
    case declaredCharset
    /// UTF-8 without any declaration, or with a few damaged bytes.
    case utf8
    /// One of the caller's legacy fallbacks, or ISO-8859-1 as the last resort.
    case fallback
  }

  public let text: String
  public let encoding: String.Encoding
  public let source: Source
}

/// Decodes HTML file bytes the way browsers do, simplified (WHATWG "encoding sniffing"):
/// BOM → declared charset → valid UTF-8 → caller fallbacks → ISO-8859-1.
///
/// The app passes `fallbackEncodings` from the user's language
/// (`legacyFallbacks(forLanguageCode:)`), so an undeclared Turkish file decodes as
/// Windows-1254 and a Japanese one as Shift_JIS. Some legacy encodings are only
/// available on Apple platforms; elsewhere decoding falls through to the next step.
public enum DocumentDecoder {
  /// Default size limit for imported files (docs/07: tuned on the oldest target device).
  public static let defaultMaxBytes = 8 * 1024 * 1024

  public static func decode(
    _ data: Data,
    fallbackEncodings: [String.Encoding] = [.windowsCP1252],
    maxBytes: Int = defaultMaxBytes
  ) throws(CoreError) -> DecodedDocument {
    guard !data.isEmpty else { throw .emptyInput }
    guard data.count <= maxBytes else {
      throw .tooLarge(byteCount: data.count, limit: maxBytes)
    }

    if let mark = byteOrderMark(of: data),
      let text = String(data: data.dropFirst(mark.length), encoding: mark.encoding)
    {
      return DecodedDocument(text: text, encoding: mark.encoding, source: .byteOrderMark)
    }

    if let encoding = declaredEncoding(in: data),
      let text = String(data: data, encoding: encoding)
    {
      return DecodedDocument(text: text, encoding: encoding, source: .declaredCharset)
    }

    if let text = String(validating: data, as: UTF8.self) {
      return DecodedDocument(text: text, encoding: .utf8, source: .utf8)
    }

    if let text = damagedUTF8(data) {
      return DecodedDocument(text: text, encoding: .utf8, source: .utf8)
    }

    for encoding in fallbackEncodings + [.isoLatin1] {
      if let text = String(data: data, encoding: encoding) {
        return DecodedDocument(text: text, encoding: encoding, source: .fallback)
      }
    }
    throw .undecodable
  }

  /// Decodes shared text (a message, or a `.txt` file with an AI answer in it). Unlike a
  /// file's, a charset declared in the page inside does not count while the bytes are
  /// valid UTF-8: apps hand text over as UTF-8 whatever the page once was.
  public static func decodeText(
    _ data: Data,
    fallbackEncodings: [String.Encoding] = [.windowsCP1252],
    maxBytes: Int = defaultMaxBytes
  ) throws(CoreError) -> String {
    if !data.isEmpty, data.count <= maxBytes, let text = String(validating: data, as: UTF8.self) {
      return text
    }
    return try decode(data, fallbackEncodings: fallbackEncodings, maxBytes: maxBytes).text
  }

  /// Legacy encodings to try for undeclared, non-UTF-8 files, by ISO 639-1 language code.
  public static func legacyFallbacks(forLanguageCode code: String?) -> [String.Encoding] {
    switch (code ?? "").lowercased() {
    case "tr", "az": [.windowsCP1254]
    case "ja": [.shiftJIS, .japaneseEUC]
    case "zh": [.gb18030, .big5]
    case "ko": [.eucKR]
    case "ru", "uk", "bg", "sr", "be", "mk", "kk", "ky", "mn": [.windowsCP1251]
    case "pl", "cs", "sk", "hu", "hr", "ro", "sl", "bs", "sq": [.windowsCP1250]
    case "el": [.windowsCP1253]
    case "ar", "fa", "ur": [.windowsArabic]
    case "he", "iw", "yi": [.windowsHebrew]
    case "th": [.windowsThai]
    case "lt", "lv", "et": [.windowsBaltic]
    case "vi": [.windowsVietnamese]
    default: [.windowsCP1252]
    }
  }

  // MARK: - Steps

  /// UTF-8 text in which a byte was lost or cut: one letter shows as "\u{FFFD}" instead of
  /// every accented letter turning into two wrong ones. Real legacy text never qualifies:
  /// its letters are mostly invalid as UTF-8 (at best about one in two pairs is not).
  static func damagedUTF8(_ data: Data) -> String? {
    let text = String(decoding: data, as: UTF8.self)
    var letters = 0
    var damaged = 0
    for scalar in text.unicodeScalars where !scalar.isASCII {
      if scalar == "\u{FFFD}" { damaged += 1 } else { letters += 1 }
    }
    return letters > 4 * damaged ? text : nil
  }

  static func byteOrderMark(of data: Data) -> (encoding: String.Encoding, length: Int)? {
    let bytes = Array(data.prefix(3))
    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { return (.utf8, 3) }
    if bytes.starts(with: [0xFF, 0xFE]) { return (.utf16LittleEndian, 2) }
    if bytes.starts(with: [0xFE, 0xFF]) { return (.utf16BigEndian, 2) }
    return nil
  }

  /// Looks for a charset declaration in the first 1024 bytes, read as ASCII-compatible text.
  static func declaredEncoding(in data: Data) -> String.Encoding? {
    guard let head = String(data: data.prefix(1024), encoding: .isoLatin1) else { return nil }
    let pattern = /<meta\b[^>]*?charset\s*=\s*["']?\s*(?<label>[A-Za-z0-9_:.+-]+)/
    guard let match = head.firstMatch(of: pattern.ignoresCase()) else { return nil }
    return CharsetLabel.encoding(for: String(match.output.label))
  }
}
