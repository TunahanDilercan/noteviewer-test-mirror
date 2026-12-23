import Foundation

/// When to come back to a note. Growing gaps, because spacing reviews out is what helps
/// people remember; the choice stays with the user.
public enum ReviewDelay: Int, CaseIterable, Sendable {
  case tomorrow = 1
  case threeDays = 3
  case week = 7

  /// The same time of day as now, that many days later (also across a clock change). A
  /// note read at night is not announced at night: 22:00–08:59 becomes 9 in the morning.
  public func date(from now: Date = .now, calendar: Calendar = .current) -> Date {
    let day = calendar.date(byAdding: .day, value: rawValue, to: now) ?? now
    let hour = calendar.component(.hour, from: now)
    guard hour >= 22 || hour < 9 else { return day }
    return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
  }
}
