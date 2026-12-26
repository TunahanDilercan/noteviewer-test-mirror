import Foundation
import Testing

@testable import Core

@Suite("Shared file name")
struct SharedFileNameTests {
  @Test(
    "A received name is kept, a title gets an ending",
    arguments: [
      ("Biyoloji.html", "Mitoz", "Biyoloji.html"),
      ("Lesson.HTM", "Mitoz", "Lesson.HTM"),
      ("lesson.txt", "Mitoz", "lesson.txt.html"),
      (nil, "Mitoz ve Mayoz", "Mitoz ve Mayoz.html"),
      (nil, "Ders 1.2", "Ders 1.2.html"),
      (nil, "", "note.html"),
      ("", "Mitoz", "Mitoz.html"),
    ] as [(String?, String, String)])
  func names(received: String?, title: String, expected: String) {
    #expect(SharedFileName.html(received, title: title) == expected)
  }

  @Test(
    "The PDF has the same name with its own ending",
    arguments: [
      ("Biyoloji.html", "x", "Biyoloji.pdf"), (nil, "Ders 1.2", "Ders 1.2.pdf"),
      (nil, "", "note.pdf"),
    ] as [(String?, String, String)])
  func pdf(received: String?, title: String, expected: String) {
    #expect(SharedFileName.pdf(received, title: title) == expected)
  }

  @Test(
    "What a path or another system cannot take is replaced or left out",
    arguments: [
      ("a/b:c\\d?e", "a-b-c-d-e.html"), ("AC/DC: 50% <b>", "AC-DC- 50- -b-.html"),
      ("two\nlines\tand a tab", "two lines and a tab.html"), ("..", "note.html"),
      ("...hidden", "hidden.html"), ("ends in a dot.", "ends in a dot.html"),
      ("   ", "note.html"), ("bell\u{7}", "bell.html"),
      ("exam\u{202E}gpj", "examgpj.html"), ("a/\u{301}b", "a-\u{301}b.html"),
      ("../../etc/passwd", "-..-etc-passwd.html"),
    ])
  func cleaned(title: String, expected: String) {
    #expect(SharedFileName.html(nil, title: title) == expected)
  }

  @Test("A name that is only an ending falls back to the title")
  func onlyEnding() {
    #expect(SharedFileName.html(".html", title: "Mitoz") == "Mitoz.html")
    #expect(SharedFileName.html(" .htm", title: "") == "note.html")
  }

  /// iOS refuses to write a file whose name is longer than 255 bytes: a long title in one of
  /// these scripts made the PDF fail.
  @Test(
    "A long title fits in every script and is not cut inside a letter",
    arguments: ["光", "ক্ষি", "क्षि", "ع", "é", "👩🏽‍🎓", "a"])
  func long(letter: String) {
    let title = String(repeating: letter, count: 120)
    for name in [
      SharedFileName.html(nil, title: title), SharedFileName.pdf(nil, title: title),
      SharedFileName.html(title + ".html", title: ""),
    ] {
      #expect(name.utf8.count <= 185)
      let base = name[..<(name.lastIndex(of: ".") ?? name.endIndex)]
      #expect(!base.isEmpty)
      #expect(base.allSatisfy { String($0) == letter })
    }
  }

  @Test("The marks the system puts around an Arabic name in an English phrase are left out")
  func phrase() {
    #expect(
      SharedFileName.pdf(phrase: "\u{2068}القلب\u{2069} (with handwriting)")
        == "القلب (with handwriting).pdf")
    #expect(SharedFileName.pdf(phrase: "Kalp (el yazısıyla)") == "Kalp (el yazısıyla).pdf")
  }

  @Test("Any title gives a name that can be written")
  func anything() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var random = SystemRandomNumberGenerator()
    let pieces = [
      ".", "/", " ", "\0", "\n", "a", "ğ", "光", "👩🏽‍🎓", "\u{202E}", "\u{301}", "%", ".html", "\\",
    ]
    for _ in 0..<500 {
      let count = Int.random(in: 0...200, using: &random)
      let title = (0..<count).map { _ in pieces.randomElement(using: &random) ?? "" }.joined()
      let name = SharedFileName.html(nil, title: title)
      #expect(name.utf8.first != UInt8(ascii: ".") && !name.utf8.contains(UInt8(ascii: "/")))
      #expect(name.utf8.reversed().starts(with: ".html".utf8.reversed()))
      try Data().write(to: folder.appending(path: name))
    }
  }
}
