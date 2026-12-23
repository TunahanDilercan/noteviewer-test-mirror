import Core
import Foundation
import Testing

@Suite("Review delay")
struct ReviewDelayTests {
  private func calendar(_ zone: String) throws -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    return calendar
  }

  private func parts(_ date: Date, _ calendar: Calendar) -> [Int] {
    let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
    return [parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0]
  }

  @Test(
    "Same time of day, that many days later",
    arguments: [(ReviewDelay.tomorrow, 24), (.threeDays, 26), (.week, 30)])
  func sameTime(delay: ReviewDelay, day: Int) throws {
    let calendar = try calendar("Europe/Istanbul")
    let now = try #require(
      calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 17, minute: 40)))
    #expect(parts(delay.date(from: now, calendar: calendar), calendar) == [12, day, 17, 40])
  }

  @Test("Never at night", arguments: [22, 23, 0, 3, 8])
  func morning(hour: Int) throws {
    let calendar = try calendar("Europe/Istanbul")
    let now = try #require(
      calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: hour, minute: 15)))
    let date = ReviewDelay.tomorrow.date(from: now, calendar: calendar)
    #expect(parts(date, calendar) == [12, 24, 9, 0])
  }

  @Test("A clock change in between keeps the time of day")
  func daylightSaving() throws {
    let calendar = try calendar("Europe/Berlin")
    let now = try #require(
      calendar.date(from: DateComponents(year: 2027, month: 3, day: 27, hour: 18)))
    let date = ReviewDelay.tomorrow.date(from: now, calendar: calendar)
    #expect(parts(date, calendar) == [3, 28, 18, 0])
  }
}
