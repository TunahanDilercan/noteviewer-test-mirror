import Foundation
import Testing

@testable import DesignSystem

@Suite("NoteAvatar initials")
struct NoteAvatarTests {
  @Test(
    "Initials follow the title's script and the locale's casing",
    arguments: [
      ("Mitoz ve Mayoz", "en", "MV"),
      ("kalkülüs", "en", "KA"),
      ("istatistik", "tr", "İS"),
      ("Newton's laws: motion", "en", "NL"),
      ("勉強ノート", "ja", "勉"),
      ("한국어 노트", "ko", "한"),
      ("   ", "en", "·"),
    ]
  )
  func initials(title: String, locale: String, expected: String) {
    #expect(NoteAvatar.initials(for: title, locale: Locale(identifier: locale)) == expected)
  }
}
