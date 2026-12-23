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
    #expect(CharsetLabel.encoding(for: "made-up") == nil)
  }

  @Test("Legacy fallbacks follow the user's language")
  func legacyFallbacks() {
    #expect(DocumentDecoder.legacyFallbacks(forLanguageCode: "tr") == [.windowsCP1254])
    #expect(DocumentDecoder.legacyFallbacks(forLanguageCode: "KO") == [.eucKR])
    #expect(DocumentDecoder.legacyFallbacks(forLanguageCode: nil) == [.windowsCP1252])
  }
}
