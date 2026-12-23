import Core
import Foundation
import Testing

@Suite("Rating rule")
struct RatingRuleTests {
  private let calendar = Calendar(identifier: .gregorian)
  private let first = Date(timeIntervalSince1970: 1_790_000_000)
  private var nextDay: Date { first.addingTimeInterval(26 * 3600) }

  private func finish(
    _ rule: inout RatingRule, at date: Date, version: String = "1.0", hasProblem: Bool = false
  ) -> Bool {
    rule.leftWrittenNote(version: version, hasProblem: hasProblem, now: date, calendar: calendar)
  }

  @Test("Not on the first day, asked once on a later one")
  func laterDay() {
    var rule = RatingRule()
    #expect(!finish(&rule, at: first))
    #expect(!finish(&rule, at: first.addingTimeInterval(60)))
    #expect(finish(&rule, at: nextDay))
    #expect(!finish(&rule, at: nextDay.addingTimeInterval(60)))
  }

  @Test("Once per version")
  func versions() {
    var rule = RatingRule()
    _ = finish(&rule, at: first)
    #expect(finish(&rule, at: nextDay, version: "1.0"))
    #expect(finish(&rule, at: nextDay, version: "1.1"))
  }

  @Test("Never beside a problem, and the chance is kept for later")
  func problem() {
    var rule = RatingRule()
    _ = finish(&rule, at: first, hasProblem: true)
    #expect(!finish(&rule, at: nextDay, hasProblem: true))
    #expect(finish(&rule, at: nextDay))
  }

  @Test("A clock set back does not count as another day")
  func clockSetBack() {
    var rule = RatingRule()
    _ = finish(&rule, at: first)
    #expect(!finish(&rule, at: first.addingTimeInterval(-48 * 3600)))
  }

  @Test("Survives a relaunch")
  func stored() throws {
    var rule = RatingRule()
    _ = finish(&rule, at: first)
    let data = try JSONEncoder().encode(rule)
    var restored = try JSONDecoder().decode(RatingRule.self, from: data)
    #expect(restored == rule)
    #expect(finish(&restored, at: nextDay))
  }
}
