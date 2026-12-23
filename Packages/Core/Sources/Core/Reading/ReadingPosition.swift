import Foundation

/// Where to return in a note, and which offset is safe to save.
///
/// Two rules keep a reader's place from being lost:
/// - Until the stored value has been read, nothing is saved: the library's copy of the
///   note can be older than the last save (leaving quickly must not write it back).
/// - Until the saved offset has really been reached on a loaded page, the last good
///   value is saved, not what the web view reports (0, or a height-clipped offset).
public struct ReadingPosition: Equatable, Sendable {
  /// The last known good offset.
  public private(set) var saved: Double
  /// True once the stored value was read (or found to be unavailable).
  public private(set) var isKnown = false
  /// True once the page reached `saved` (or the user scrolled on their own).
  public private(set) var isApplied = false

  /// - Parameter libraryValue: the offset in the library's (possibly older) copy.
  public init(libraryValue: Double) {
    saved = max(0, libraryValue)
  }

  /// The stored offset; nil when it could not be read (the library value is kept).
  public mutating func refresh(fromStore value: Double?) {
    defer { isKnown = true }
    guard !isApplied, let value else { return }
    saved = max(0, value)
  }

  /// The page is showing `saved`.
  public mutating func markApplied() {
    isApplied = true
  }

  /// The user scrolled before the restore finished: from now on their place counts.
  public mutating func userTookOver() {
    isKnown = true
    isApplied = true
  }

  /// The offset to store when leaving or backgrounding, or nil to store nothing.
  public func offsetToSave(current: Double) -> Double? {
    guard isKnown else { return nil }
    return isApplied ? max(0, current) : saved
  }

  /// The page is about to be rebuilt (reset answers, repair, writing mode): keep the
  /// current place and apply it again after the next load.
  public mutating func pageWillReload(current: Double) {
    if let offset = offsetToSave(current: current) { saved = offset }
    isApplied = false
  }
}

/// What one attempt to scroll to a saved offset achieved.
public enum ScrollAttempt: Equatable, Sendable {
  case reached
  /// No page or no layout yet.
  case notReady
  /// The page is not tall enough yet; scrolled as far as it goes.
  case stoppedShort(at: Double)
}

public enum ScrollRestoreOutcome: Equatable, Sendable {
  case reached
  /// The user scrolled while the page was still loading: their place wins.
  case userMoved
  /// The offset could not be reached in time; the saved place stays untouched.
  case gaveUp
}

/// Retries scrolling to a saved offset while a long page is still laying out, instead
/// of trying once after a fixed delay and calling it done.
public struct ScrollRestorer: Sendable {
  public var attempts: Int
  public var interval: Duration
  /// Movement (points) not caused by the restorer that counts as the user scrolling.
  public var tolerance: Double

  public init(attempts: Int = 20, interval: Duration = .milliseconds(150), tolerance: Double = 2) {
    self.attempts = attempts
    self.interval = interval
    self.tolerance = tolerance
  }

  @MainActor
  public func run(
    target: Double,
    currentOffset: () -> Double,
    scroll: (Double) -> ScrollAttempt,
    wait: (Duration) async -> Void
  ) async -> ScrollRestoreOutcome {
    var expected = currentOffset()
    for _ in 0..<attempts {
      await wait(interval)
      if Task.isCancelled { return .gaveUp }
      if abs(currentOffset() - expected) > tolerance { return .userMoved }
      switch scroll(target) {
      case .reached: return .reached
      case .notReady: continue
      case .stoppedShort(let offset): expected = offset
      }
    }
    return .gaveUp
  }
}
