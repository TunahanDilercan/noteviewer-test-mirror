/// Finds the same place in a note's two layouts: the live page (one long scroll) and the
/// working copy for writing (fixed pages). There is no exact match without reading the
/// page's text, which the reader never does, so the share of the note above the reader's
/// eyes decides. Measured on long notes: within one page of the right one (docs/20 K3).
public struct ReadingPlace: Equatable, Sendable {
  /// How far down the note, 0 (start) to 1 (end).
  public let fraction: Double

  init(fraction: Double) {
    self.fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
  }

  /// The place at the top of the screen; nil while the page has no layout to measure.
  /// A note scrolled as far as it goes is being read at its end, not one screen earlier.
  public init?(offset: Double, viewportHeight: Double, contentHeight: Double) {
    guard contentHeight > 0, viewportHeight > 0, offset.isFinite else { return nil }
    let furthest = contentHeight - viewportHeight
    let isAtEnd = furthest > 1 && offset >= furthest - 1
    self.init(fraction: isAtEnd ? 1 : offset / contentHeight)
  }

  /// The start of a page (0-based) of the working copy.
  public init?(page: Int, pageCount: Int) {
    guard pageCount > 0, (0..<pageCount).contains(page) else { return nil }
    self.init(fraction: Double(page) / Double(pageCount))
  }

  /// The page (0-based) this place falls on.
  public func page(of pageCount: Int) -> Int {
    guard pageCount > 0 else { return 0 }
    // The small addition undoes rounding: page 1001 of 1270 must not come back as 1000.
    return min(Int(fraction * Double(pageCount) + 1e-6), pageCount - 1)
  }

  /// The scroll offset that puts this place at the top of the screen, as far as the page
  /// can scroll. A whole point, rounded up: a scroll view rounds to its pixels, and a
  /// page's start rounded down would be read back as the end of the page before.
  public func offset(viewportHeight: Double, contentHeight: Double) -> Double {
    min((fraction * contentHeight - 1e-6).rounded(.up), max(0, contentHeight - viewportHeight))
  }
}

/// Keeps the live page and the writing view on the same place while the student goes back
/// and forth. One side moves only when the other one was moved, so a glance at the other
/// view and back never loses a place.
public struct WritingPlaces: Equatable, Sendable {
  private struct Link: Equatable, Sendable {
    /// The place on the live page; nil when it could not be measured (still loading).
    var reading: ReadingPlace?
    /// The page of the working copy that belongs to `reading`.
    var anchor: Int
    /// The page on screen when the writing view was last left.
    var lastShown: Int
  }

  private var link: Link?

  public init() {}

  /// The page (0-based) the writing view opens on: where the student was reading. If they
  /// did not scroll since they left the writing view, the page they left. A note opened
  /// for the first time shows its writing (`lastWrittenPage`).
  public mutating func open(
    reading: ReadingPlace?, lastWrittenPage: Int?, pageCount: Int
  ) -> Int {
    let last = max(pageCount - 1, 0)
    if var link, isSame(link.reading, reading, pageCount: pageCount) {
      link.lastShown = min(link.lastShown, last)
      self.link = link
      return link.lastShown
    }
    let page = (link == nil ? lastWrittenPage : nil) ?? reading?.page(of: pageCount) ?? 0
    let opened = min(max(page, 0), last)
    link = Link(reading: reading, anchor: opened, lastShown: opened)
    return opened
  }

  /// Leaving the writing view. Returns where the live page should go, or nil to leave it
  /// alone because the page it belongs to is still on screen. The page it belongs to does
  /// not creep along: after several short visits the live page still follows.
  public mutating func close(
    currentPage: Int?, visiblePages: Set<Int>, reading: ReadingPlace?, pageCount: Int
  ) -> ReadingPlace? {
    guard let anchor = link?.anchor, let currentPage else { return nil }
    if visiblePages.contains(anchor) || currentPage == anchor {
      // The first place measured stays: many short steps must add up to a move.
      link = Link(reading: link?.reading ?? reading, anchor: anchor, lastShown: currentPage)
      return nil
    }
    let target = ReadingPlace(page: currentPage, pageCount: pageCount)
    link = Link(reading: target, anchor: currentPage, lastShown: currentPage)
    return target
  }

  /// Where the live page really is: after `close` moved it (near its end it cannot scroll
  /// all the way), and once it finished loading if the writing view was used before that.
  public mutating func settled(reading: ReadingPlace?) {
    link?.reading = reading
  }

  /// Less than half a page apart. Two unmeasured places count as the same: nothing says
  /// the student moved.
  private func isSame(_ lhs: ReadingPlace?, _ rhs: ReadingPlace?, pageCount: Int) -> Bool {
    guard let lhs, let rhs else { return lhs == rhs }
    return abs(lhs.fraction - rhs.fraction) * Double(pageCount) < 0.5
  }
}
