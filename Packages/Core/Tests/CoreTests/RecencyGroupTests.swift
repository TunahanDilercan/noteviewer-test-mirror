import Core
import Foundation
import Testing

@Suite("Recency groups")
struct RecencyGroupTests {
  private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Istanbul") ?? .gmt
    return calendar
  }()

  private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
    try #require(
      calendar.date(
        from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
  }

  @Test("Days start at midnight where the user is, not 24 hours ago")
  func boundaries() throws {
    let now = try date(23, 9)
    func group(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> RecencyGroup {
      RecencyGroup.of(try date(day, hour, minute), now: now, calendar: calendar)
    }
    #expect(try group(23, 0) == .today)
    #expect(try group(22, 23, 59) == .previousWeek, "yesterday evening is not today")
    #expect(try group(16, 0) == .previousWeek)
    #expect(try group(15, 23, 59) == .earlier)
    #expect(try group(24, 12) == .today, "a date in the future after a clock change")
  }

  @Test("Keeps the order and leaves out empty groups")
  func split() throws {
    let now = try date(23, 9)
    let items = [try date(23, 8), try date(23, 7), try date(1, 7)]
    let groups = RecencyGroup.split(items, now: now, calendar: calendar) { $0 }
    #expect(groups.map(\.group) == [.today, .earlier])
    #expect(groups.map(\.items) == [[items[0], items[1]], [items[2]]])
    #expect(RecencyGroup.split([Date](), now: now, calendar: calendar) { $0 }.isEmpty)
  }
}
