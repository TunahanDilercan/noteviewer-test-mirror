import Foundation

/// When Apple's rating window may be asked for: someone wrote on a note, came back to
/// their writing on another day, and is done with it for now. At most once per app
/// version; the system itself shows the window at most three times a year.
public struct RatingRule: Codable, Equatable, Sendable {
  /// The first day a note with writing was left.
  public private(set) var firstWriting: Date?
  public private(set) var askedVersion: String?

  public init() {}

  /// The user left a note that has their writing on it. Returns whether to ask now; the
  /// version counts as asked only once the window was really asked for (`asked`).
  /// - Parameter hasProblem: an error or an unsaved or conflicted drawing. Then nothing is
  ///   asked, but the day still counts.
  public mutating func leftWrittenNote(
    version: String, hasProblem: Bool, now: Date = .now, calendar: Calendar = .current
  ) -> Bool {
    guard let first = firstWriting else {
      firstWriting = now
      return false
    }
    guard !hasProblem, askedVersion != version, now > first,
      !calendar.isDate(first, inSameDayAs: now)
    else { return false }
    return true
  }

  public mutating func asked(version: String) {
    askedVersion = version
  }
}
