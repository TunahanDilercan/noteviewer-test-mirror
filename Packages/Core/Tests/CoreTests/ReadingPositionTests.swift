import Foundation
import Testing

@testable import Core

@Suite("Reading position")
struct ReadingPositionTests {
  @Test("Leaving before the stored place was read writes nothing (no stale library value)")
  func nothingSavedBeforeStoreRead() {
    // Library copy says 0, the store has 1 800: leaving now must not write 0 back.
    let position = ReadingPosition(libraryValue: 0)
    #expect(position.offsetToSave(current: 0) == nil)
  }

  @Test("Opened and closed at once: the stored place is kept, not the web view's 0")
  func openAndCloseImmediately() {
    var position = ReadingPosition(libraryValue: 0)
    position.refresh(fromStore: 1_800)
    #expect(position.offsetToSave(current: 0) == 1_800)
  }

  @Test("Store unavailable: the library value is used, saving is allowed")
  func storeUnavailable() {
    var position = ReadingPosition(libraryValue: 640)
    position.refresh(fromStore: nil)
    #expect(position.offsetToSave(current: 0) == 640)
  }

  @Test("After the place is reached, the page's own offset is saved")
  func savesCurrentAfterApply() {
    var position = ReadingPosition(libraryValue: 300)
    position.refresh(fromStore: 300)
    position.markApplied()
    #expect(position.offsetToSave(current: 750) == 750)
    position.refresh(fromStore: 10)
    #expect(position.saved == 300, "an applied page is the newer truth")
  }

  @Test("Rebuilding the page keeps the current place for the next load")
  func reloadKeepsPlace() {
    var position = ReadingPosition(libraryValue: 300)
    position.refresh(fromStore: 300)
    position.markApplied()
    position.pageWillReload(current: 640)
    #expect(position.saved == 640)
    #expect(position.offsetToSave(current: 0) == 640)
  }
}

@Suite("Scroll restorer")
@MainActor
struct ScrollRestorerTests {
  /// A page whose height grows over time, like a long note still laying out.
  final class FakePage {
    var offset: Double = 0
    var heights: [Double]
    var viewport: Double = 800
    var userScroll: (afterAttempt: Int, to: Double)?
    private(set) var attempts = 0

    init(heights: [Double]) { self.heights = heights }

    func scroll(to target: Double) -> ScrollAttempt {
      attempts += 1
      let height = heights[min(attempts - 1, heights.count - 1)]
      guard height > 0 else { return .notReady }
      let maxOffset = max(0, height - viewport)
      offset = min(target, maxOffset)
      return offset >= target ? .reached : .stoppedShort(at: offset)
    }

    func wait() {
      if let userScroll, attempts == userScroll.afterAttempt { offset = userScroll.to }
    }
  }

  private let restorer = ScrollRestorer(attempts: 10, interval: .zero)

  @Test("Delayed layout: keeps trying until the page is tall enough")
  func delayedLayoutReachesTarget() async {
    let page = FakePage(heights: [0, 0, 1_200, 2_000, 6_000])
    let outcome = await restorer.run(
      target: 3_000, currentOffset: { page.offset }, scroll: page.scroll(to:),
      wait: { _ in page.wait() })
    #expect(outcome == .reached)
    #expect(page.offset == 3_000)
  }

  @Test("Never tall enough: gives up and the last good place is kept, not the clipped one")
  func clippedOffsetIsNotAccepted() async {
    let page = FakePage(heights: [1_500])
    var position = ReadingPosition(libraryValue: 0)
    position.refresh(fromStore: 3_000)
    let outcome = await restorer.run(
      target: position.saved, currentOffset: { page.offset }, scroll: page.scroll(to:),
      wait: { _ in page.wait() })
    #expect(outcome == .gaveUp)
    #expect(page.offset == 700, "the page stopped short")
    #expect(position.offsetToSave(current: page.offset) == 3_000)
  }

  @Test("The user scrolls while the page loads: their place wins")
  func userScrollWins() async {
    let page = FakePage(heights: [1_500])
    page.userScroll = (afterAttempt: 2, to: 200)
    var position = ReadingPosition(libraryValue: 0)
    position.refresh(fromStore: 3_000)
    let outcome = await restorer.run(
      target: position.saved, currentOffset: { page.offset }, scroll: page.scroll(to:),
      wait: { _ in page.wait() })
    #expect(outcome == .userMoved)
    position.userTookOver()
    #expect(position.offsetToSave(current: page.offset) == 200)
  }
}
