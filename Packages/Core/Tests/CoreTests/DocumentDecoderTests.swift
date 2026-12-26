import Foundation
import Testing

@testable import Core

@Suite("DocumentDecoder")
struct DocumentDecoderTests {
  @Test("Valid UTF-8 without declaration")
  func plainUTF8() throws {
    let decoded = try DocumentDecoder.decode(Data("<p>Çalışma 勉強</p>".utf8))
    #expect(decoded.text == "<p>Çalışma 勉強</p>")
    #expect(decoded.source == .utf8)
  }

  @Test("UTF-8 byte order mark is detected and removed")
  func utf8BOM() throws {
    let decoded = try DocumentDecoder.decode(Data([0xEF, 0xBB, 0xBF]) + Data("<p>ğ</p>".utf8))
    #expect(decoded.text == "<p>ğ</p>")
    #expect(decoded.source == .byteOrderMark)
  }

  @Test("UTF-16 little-endian byte order mark")
  func utf16BOM() throws {
    let body = try #require("<p>ğ</p>".data(using: .utf16LittleEndian))
    let decoded = try DocumentDecoder.decode(Data([0xFF, 0xFE]) + body)
    #expect(decoded.text == "<p>ğ</p>")
    #expect(decoded.encoding == .utf16LittleEndian)
  }

  @Test("Declared UTF-8 charset wins")
  func declaredUTF8() throws {
    let decoded = try DocumentDecoder.decode(Data("<meta charset=\"UTF-8\"><p>é</p>".utf8))
    #expect(decoded.source == .declaredCharset)
    #expect(decoded.text.contains("é"))
  }

  @Test("One damaged byte costs one letter, not every accented letter")
  func damagedUTF8() throws {
    var bytes = Data("<p>Çalışma öğüdü: şekli çiz</p>".utf8)
    bytes.append(0xC5)  // the first half of a letter, cut off
    for fallbacks in [[String.Encoding.windowsCP1252], [.windowsCP1254]] {
      let decoded = try DocumentDecoder.decode(bytes, fallbackEncodings: fallbacks)
      #expect(decoded.text == "<p>Çalışma öğüdü: şekli çiz</p>\u{FFFD}")
      #expect(try DocumentDecoder.decodeText(bytes, fallbackEncodings: fallbacks) == decoded.text)
    }
  }

  @Test("Invalid UTF-8 falls back to a legacy encoding")
  func fallback() throws {
    let decoded = try DocumentDecoder.decode(Data([0x63, 0x61, 0x66, 0xE9]))
    #expect(decoded.text == "café")
    #expect(decoded.source == .fallback)
  }

  #if canImport(Darwin)
  @Test("Declared Windows-1254 decodes Turkish letters")
  func declaredTurkish() throws {
    let head = Data(
      "<meta http-equiv=\"Content-Type\" content=\"text/html; charset=windows-1254\"><p>".utf8)
    let decoded = try DocumentDecoder.decode(head + Data([0xFD, 0xFE, 0xF0]) + Data("</p>".utf8))
    #expect(decoded.text.contains("ışğ"))
    #expect(decoded.source == .declaredCharset)
  }

  @Test("Undeclared Shift_JIS decodes with the Japanese fallback")
  func shiftJISFallback() throws {
    let bytes = try #require("勉強".data(using: .shiftJIS))
    let decoded = try DocumentDecoder.decode(
      bytes, fallbackEncodings: DocumentDecoder.legacyFallbacks(forLanguageCode: "ja"))
    #expect(decoded.text == "勉強")
  }

  /// Bytes as an old editor wrote them, once declared in the page and once only guessed from
  /// the user's language.
  @Test(
    "An old page keeps its letters in every script the app speaks",
    arguments: [
      ("ar", "windows-1256", [0xD3, 0xE1, 0xC7, 0xE3], "سلام"),
      ("he", "windows-1255", [0xF9, 0xEC, 0xE5, 0xED], "שלום"),
      ("th", "tis-620", [0xE4, 0xB7, 0xC2], "ไทย"),
      ("lt", "windows-1257", [0xE0, 0xFE], "ąž"),
      ("vi", "windows-1258", [0xF0, 0xF5, 0xFD], "đơư"),
      ("ru", "windows-1251", [0xCF, 0xF0, 0xE8], "При"),
      ("el", "windows-1253", [0xE1, 0xE2, 0xE3], "αβγ"),
      ("pl", "windows-1250", [0xB9, 0xEA, 0xB3], "ąęł"),
      ("tr", "windows-1254", [0xFD, 0xFE, 0xF0], "ışğ"),
      (nil, "koi8-r", [0xF0, 0xD2, 0xC9], "При"), (nil, "koi8-u", [0xA4, 0xA6, 0xA7], "єії"),
      (nil, "iso-8859-5", [0xBF, 0xE0, 0xD8], "При"),
      (nil, "iso-8859-6", [0xD3, 0xE4, 0xC7, 0xE5], "سلام"),
      (nil, "iso-8859-7", [0xE1, 0xE2], "αβ"),
      (nil, "iso-8859-8", [0xF9, 0xEC, 0xE5, 0xED], "שלום"),
      (nil, "iso-8859-15", [0xA4], "€"), (nil, "iso-8859-2", [0xB1, 0xEA], "ąę"),
      (nil, "euc-jp", [0xCA, 0xD9, 0xB6, 0xAF], "勉強"), (nil, "euc-kr", [0xB0, 0xA1], "가"),
      (nil, "gbk", [0xD1, 0xA7], "学"), (nil, "big5", [0xBE, 0xC7], "學"),
    ] as [(String?, String, [UInt8], String)])
  func oldPages(language: String?, label: String, bytes: [UInt8], expected: String) throws {
    let declared = Data("<meta charset=\(label)><p>".utf8) + Data(bytes)
    let page = try DocumentDecoder.decode(declared, fallbackEncodings: [])
    #expect(page.text.hasSuffix("<p>" + expected), "\(page.text)")
    #expect(page.source == .declaredCharset)
    guard let language else { return }
    let guessed = try DocumentDecoder.decode(
      Data(bytes), fallbackEncodings: DocumentDecoder.legacyFallbacks(forLanguageCode: language))
    #expect(guessed.text == expected)
  }
  #endif

  @Test("Shared text is UTF-8 whatever the page inside declares")
  func sharedTextIgnoresDeclaration() throws {
    let page = "<html><head><meta charset=\"windows-1254\"></head><body>ışğ</body></html>"
    #expect(try DocumentDecoder.decodeText(Data(page.utf8)) == page)
  }

  @Test("A shared text file in another encoding keeps its letters")
  func sharedTextFallsBack() throws {
    #expect(try DocumentDecoder.decodeText(Data([0x63, 0x61, 0x66, 0xE9])) == "café")
    let utf16 = Data([0xFF, 0xFE, 0x31, 0x01, 0x5F, 0x01])
    #expect(try DocumentDecoder.decodeText(utf16) == "ış")
  }

  @Test("Empty and oversized shared text throw the same errors as a file")
  func sharedTextErrors() {
    #expect(throws: CoreError.emptyInput) { try DocumentDecoder.decodeText(Data()) }
    #expect(throws: CoreError.tooLarge(byteCount: 10, limit: 4)) {
      try DocumentDecoder.decodeText(Data(repeating: 0x61, count: 10), maxBytes: 4)
    }
  }

  @Test("Empty and oversized input throw typed errors")
  func errors() {
    #expect(throws: CoreError.emptyInput) { try DocumentDecoder.decode(Data()) }
    #expect(throws: CoreError.tooLarge(byteCount: 10, limit: 4)) {
      try DocumentDecoder.decode(Data(repeating: 0x61, count: 10), maxBytes: 4)
    }
  }

  @Test("Charset labels follow the WHATWG mapping")
  func labels() {
    #expect(CharsetLabel.encoding(for: "UTF8") == .utf8)
    #expect(CharsetLabel.encoding(for: "latin1") == .windowsCP1252)
    #expect(CharsetLabel.encoding(for: "ISO-8859-9") == .windowsCP1254)
    #expect(CharsetLabel.encoding(for: "Shift_JIS") == .shiftJIS)
    #expect(CharsetLabel.encoding(for: "gb2312") == .gb18030)
    #expect(CharsetLabel.encoding(for: "Windows-1256") == .windowsArabic)
    #expect(CharsetLabel.encoding(for: "TIS-620") == .windowsThai)
    #expect(CharsetLabel.encoding(for: "KOI8-R") == .koi8R)
    #expect(CharsetLabel.encoding(for: "made-up") == nil)
  }

  @Test("Legacy fallbacks follow the user's language")
  func legacyFallbacks() {
    #expect(DocumentDecoder.legacyFallbacks(forLanguageCode: "tr") == [.windowsCP1254])
    #expect(DocumentDecoder.legacyFallbacks(forLanguageCode: "KO") == [.eucKR])
    #expect(DocumentDecoder.legacyFallbacks(forLanguageCode: "ur") == [.windowsArabic])
    #expect(DocumentDecoder.legacyFallbacks(forLanguageCode: nil) == [.windowsCP1252])
  }
}
