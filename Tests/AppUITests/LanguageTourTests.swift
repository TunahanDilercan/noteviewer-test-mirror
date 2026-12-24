import XCTest

/// The same walk in languages with another script, another direction or long words, to look
/// at them. Runs only where languages are named (`TEST_RUNNER_TOUR_LANGUAGES="he fa my"`),
/// so an ordinary run does not get longer.
final class LanguageTourTests: ScreenTourCase {
  @MainActor
  func testTourNamedLanguages() throws {
    let named = ProcessInfo.processInfo.environment["TOUR_LANGUAGES"] ?? ""
    let languages = named.split(separator: " ").map(String.init)
    try XCTSkipIf(languages.isEmpty, "no languages named")
    for language in languages {
      try XCTContext.runActivity(named: language) { _ in
        try tour("lang-\(language)", language: language, locale: language)
      }
    }
  }
}
