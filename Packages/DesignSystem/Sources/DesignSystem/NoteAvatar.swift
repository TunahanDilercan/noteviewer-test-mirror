import SwiftUI
import UIKit

/// Typographic avatar for a note row: up to two initials on a tinted rounded square.
/// Decorative only; hidden from VoiceOver because the row already reads the title.
public struct NoteAvatar: View {
  @ScaledMetric(relativeTo: .body) private var size = Metrics.rowAvatar
  @Environment(\.locale) private var locale

  private let title: String

  public init(title: String) {
    self.title = title
  }

  public var body: some View {
    Text(verbatim: Self.initials(for: title, locale: locale))
      .font(.headline)
      .foregroundStyle(.tint)
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .frame(width: size, height: size)
      // The tint lies on the screen's own color, never on the gray of a selected row: there
      // the letters would be too faint.
      .background(Color.accentColor.opacity(0.15), in: .rect(cornerRadius: size * 0.28))
      .background(Color(uiColor: .systemBackground), in: .rect(cornerRadius: size * 0.28))
      .accessibilityHidden(true)
  }

  /// "Mitoz ve Mayoz" → "MV", "kalkülüs" → "KA", "勉強ノート" → "勉".
  /// Ideographic, kana and Hangul titles use a single character. Pure text: callable
  /// from any isolation.
  public nonisolated static func initials(for title: String, locale: Locale) -> String {
    var words: [Substring] = []
    for word in title.split(separator: " ", omittingEmptySubsequences: true) {
      var start = word.startIndex
      while start < word.endIndex, !(word[start].isLetter || word[start].isNumber) {
        start = word.index(after: start)
      }
      if start < word.endIndex { words.append(word[start...]) }
    }
    guard let first = words.first, let firstCharacter = first.first else { return "·" }
    if isWideScript(firstCharacter) { return String(firstCharacter) }

    let letters: String
    if words.count >= 2, let second = words[1].first {
      letters = String(firstCharacter) + String(second)
    } else {
      letters = String(first.prefix(2))
    }
    return letters.uppercased(with: locale)
  }

  private nonisolated static func isWideScript(_ character: Character) -> Bool {
    guard let scalar = character.unicodeScalars.first else { return false }
    let value = scalar.value
    let isKana = (0x3040...0x30FF).contains(value)
    let isHangul = (0xAC00...0xD7A3).contains(value)
    return scalar.properties.isIdeographic || isKana || isHangul
  }
}

#Preview {
  HStack {
    NoteAvatar(title: "Mitoz ve Mayoz")
    NoteAvatar(title: "istatistik")
    NoteAvatar(title: "勉強ノート")
  }
  .environment(\.locale, Locale(identifier: "tr"))
  .padding()
}
