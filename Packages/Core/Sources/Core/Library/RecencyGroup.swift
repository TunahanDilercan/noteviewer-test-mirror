import Foundation

/// The items listed under one heading.
public struct RecencySection<Item>: Identifiable {
  public let group: RecencyGroup
  public let items: [Item]
  public var id: RecencyGroup { group }
}

/// The heading a note is listed under in the library, by when it was last opened.
public enum RecencyGroup: Int, CaseIterable, Sendable {
  case today
  case previousWeek
  case earlier

  public static func of(
    _ date: Date, now: Date = .now, calendar: Calendar = .current
  ) -> RecencyGroup {
    let today = calendar.startOfDay(for: now)
    // A clock that was set back must not hide a note under "Earlier".
    if date >= today { return .today }
    guard let weekAgo = calendar.date(byAdding: .day, value: -7, to: today) else {
      return .earlier
    }
    return date >= weekAgo ? .previousWeek : .earlier
  }

  /// Splits items into groups, newest group first. The order inside a group is kept, and
  /// empty groups are left out.
  public static func split<Item>(
    _ items: [Item], now: Date = .now, calendar: Calendar = .current,
    date: (Item) -> Date
  ) -> [RecencySection<Item>] {
    let groups = Dictionary(grouping: items) { of(date($0), now: now, calendar: calendar) }
    return allCases.compactMap { group in
      groups[group].map { RecencySection(group: group, items: $0) }
    }
  }
}
