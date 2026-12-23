import Foundation

extension String.Encoding {
  /// GB 18030 (superset of GBK and GB2312). `kCFStringEncodingGB_18030_2000` as NSStringEncoding.
  public static let gb18030 = String.Encoding(rawValue: 0x8000_0632)
  /// EUC-KR (Korean). `kCFStringEncodingEUC_KR` as NSStringEncoding.
  public static let eucKR = String.Encoding(rawValue: 0x8000_0940)
  /// Big5 (Traditional Chinese). `kCFStringEncodingBig5` as NSStringEncoding.
  public static let big5 = String.Encoding(rawValue: 0x8000_0A03)
}

/// Maps `charset` labels found in HTML to encodings, following the WHATWG Encoding
/// Standard where it matters (e.g. "iso-8859-1" means Windows-1252, a declared UTF-16
/// in a meta tag means UTF-8).
enum CharsetLabel {
  static func encoding(for label: String) -> String.Encoding? {
    switch label.lowercased() {
    case "utf-8", "utf8", "unicode-1-1-utf-8", "utf-16", "utf-16le", "utf-16be":
      .utf8
    case "iso-8859-1", "latin1", "l1", "us-ascii", "ascii", "windows-1252", "cp1252",
      "x-cp1252":
      .windowsCP1252
    case "iso-8859-9", "windows-1254", "cp1254", "latin5", "l5", "x-cp1254":
      .windowsCP1254
    case "windows-1250", "cp1250", "x-cp1250":
      .windowsCP1250
    case "iso-8859-2", "latin2", "l2":
      .isoLatin2
    case "windows-1251", "cp1251", "x-cp1251":
      .windowsCP1251
    case "windows-1253", "cp1253", "x-cp1253":
      .windowsCP1253
    case "shift_jis", "shift-jis", "sjis", "windows-31j", "ms_kanji", "x-sjis", "csshiftjis":
      .shiftJIS
    case "euc-jp", "x-euc-jp":
      .japaneseEUC
    case "iso-2022-jp", "csiso2022jp":
      .iso2022JP
    case "gbk", "gb2312", "gb18030", "x-gbk", "chinese", "csgb2312":
      .gb18030
    case "euc-kr", "ks_c_5601-1987", "korean", "windows-949", "cseuckr":
      .eucKR
    case "big5", "big5-hkscs", "csbig5", "x-x-big5":
      .big5
    default:
      nil
    }
  }
}
