import Core
import ReaderKit

/// Write opens where the student was reading, and Page comes back to the page they went
/// to while writing. The rule is Core's `WritingPlaces`; this connects it to the two views.
@MainActor
final class WritingPlaceKeeper {
  private var places = WritingPlaces()
  /// The writing view was left before the live page was ready, so where the page really
  /// is has not been noted yet (`pageIsReady`).
  private(set) var isWaitingForPage = false
  /// Where the live page has to go once it is ready; nil to leave it where it is.
  private var waitingTarget: ReadingPlace?

  /// Chooses the page the writing view opens on. Call before it comes on screen.
  /// - Parameter reading: the place on the live page, nil while it is not ready.
  func open(_ ink: InkController, session: InkSession, reading: ReadingPlace?) {
    ink.openingPage = places.open(
      reading: reading ?? waitingTarget, lastWrittenPage: session.lastWrittenPage,
      pageCount: session.workingCopy?.pageCount ?? 1)
  }

  /// The writing view is closing. Call while its pages are still on screen.
  /// - Returns: whether the live page was moved.
  func close(_ ink: InkController, reader: ReaderController, reading: ReadingPlace?) -> Bool {
    guard let shown = ink.shownPages else { return false }
    let target = places.close(
      currentPage: shown.current, visiblePages: shown.visible, reading: reading,
      pageCount: shown.count)
    guard reading != nil else {
      isWaitingForPage = true
      waitingTarget = target ?? waitingTarget
      return false
    }
    // A newer place than the one still waiting, if there is one.
    let goal = target ?? waitingTarget
    stopWaiting()
    guard let goal else { return false }
    return move(reader, to: goal) == .reached
  }

  /// The student moved the page themselves, or it never got a layout: it stays where it is.
  /// Without this a later reload (a quiz starting over) would jump to an old place.
  func stopWaiting() {
    isWaitingForPage = false
    waitingTarget = nil
  }

  /// The live page finished loading and is back at its saved place.
  /// - Returns: what moving it achieved (`notReady`: try again); nil when it stays.
  func pageIsReady(_ reader: ReaderController, reading: ReadingPlace?) -> ScrollAttempt? {
    guard isWaitingForPage else { return nil }
    guard let target = waitingTarget else {
      places.settled(reading: reading)
      stopWaiting()
      return nil
    }
    let result = move(reader, to: target)
    if result == .reached { stopWaiting() }
    return result
  }

  /// Near its end the page cannot scroll all the way, so where it stopped is what counts.
  private func move(_ reader: ReaderController, to target: ReadingPlace) -> ScrollAttempt {
    let result = reader.scroll(to: target)
    if result == .reached { places.settled(reading: reader.place(atOffset: reader.scrollOffset)) }
    return result
  }
}
