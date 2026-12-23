import Foundation

/// What the reader does with a JavaScript dialog (`alert`, `confirm`, `prompt`).
public enum DialogDecision: Equatable, Sendable {
  /// Show it as usual.
  case show
  /// Show it with an extra "Stop Dialogs from This Note" button.
  case showWithStopOption
  /// The user stopped this note's dialogs: answer as cancelled without showing.
  case suppress
}

/// Gives the user a way out of dialogs that keep coming back (docs/09 §5.5).
///
/// A page that opens a new dialog as soon as the last one is closed (an `alert` in a
/// loop) would leave the user no moment to tap Back. Timing alone cannot tell such a
/// loop from a student who answers a quiz quickly (WebKit does not say whether a
/// dialog followed a tap), so nothing is ever dropped on a guess: once dialogs come
/// back quickly (`rapidGap`), each one also offers "Stop Dialogs from This Note".
/// The loop's victim leaves with one tap; the fast student keeps tapping OK and keeps
/// getting feedback. Only the user's choice stops dialogs, until the note reloads.
public struct DialogLimiter: Sendable {
  public let rapidGap: TimeInterval
  /// Rapid dialogs in a row before the stop button is offered.
  public let offerStopAfter: Int
  public private(set) var isStopped = false
  private var lastDismissal: Date?
  private var rapidInARow = 0

  public init(rapidGap: TimeInterval = 1, offerStopAfter: Int = 2) {
    self.rapidGap = rapidGap
    self.offerStopAfter = offerStopAfter
  }

  /// How to handle a dialog requested now.
  public mutating func decide(at now: Date) -> DialogDecision {
    guard !isStopped else { return .suppress }
    if let lastDismissal, now.timeIntervalSince(lastDismissal) < rapidGap {
      rapidInARow += 1
    } else {
      rapidInARow = 0
    }
    return rapidInARow >= offerStopAfter ? .showWithStopOption : .show
  }

  /// The user closed the dialog (any button).
  public mutating func dialogClosed(at now: Date) {
    lastDismissal = now
  }

  /// The user chose "Stop Dialogs from This Note".
  public mutating func stopDialogs() {
    isStopped = true
  }

  /// The note was loaded again.
  public mutating func reset() {
    self = DialogLimiter(rapidGap: rapidGap, offerStopAfter: offerStopAfter)
  }
}
