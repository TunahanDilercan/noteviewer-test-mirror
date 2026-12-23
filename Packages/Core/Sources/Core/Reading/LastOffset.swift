/// Where the reader was when the page's process died.
///
/// WebKit may put the scroll view back at the top before it tells anyone. A top reached
/// right before the news is that reset; a top the reader has been at for longer is where
/// they really were.
public struct LastOffset: Sendable {
  /// The reset and the news of the crash come together; a second is plenty.
  static let resetWindow: Duration = .seconds(1)

  private var current: Double = 0
  private var belowTop: Double = 0
  private var topSince: ContinuousClock.Instant?

  public init() {}

  public mutating func moved(to offset: Double, at now: ContinuousClock.Instant) {
    current = offset
    if offset > 0 {
      belowTop = offset
      topSince = nil
    } else if topSince == nil {
      topSince = now
    }
  }

  public func beforeCrash(at now: ContinuousClock.Instant) -> Double {
    guard let topSince, topSince.duration(to: now) < Self.resetWindow else {
      return max(0, current)
    }
    return belowTop
  }
}
