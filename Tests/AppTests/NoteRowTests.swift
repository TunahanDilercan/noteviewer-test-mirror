import Foundation
import Testing

@testable import HTMLAIViewer

@MainActor
@Suite("Library row")
struct NoteRowTests {
  @Test("The first minute is now, older dates stay as they are")
  func shownDate() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(NoteRow.shownDate(now.addingTimeInterval(-8), now: now) == now)
    #expect(NoteRow.shownDate(now.addingTimeInterval(3600), now: now) == now)
    let older = now.addingTimeInterval(-60)
    #expect(NoteRow.shownDate(older, now: now) == older)
  }

  @Test("Now is a word, not a number of seconds", arguments: ["en", "tr", "de", "ja", "ar"])
  func nowIsAWord(language: String) {
    let style = Date.RelativeFormatStyle(
      presentation: .named, locale: Locale(identifier: language))
    let text = NoteRow.shownDate(.now.addingTimeInterval(-8)).formatted(style)
    let hasNumber = text.contains { $0.isNumber }
    #expect(!hasNumber, "\(text)")
  }
}
