import Foundation
import Testing

@testable import Core

@Suite("DialogLimiter")
struct DialogLimiterTests {
  private let start = Date(timeIntervalSinceReferenceDate: 0)

  /// What a user saw while a page requested `count` dialogs, each `gap` seconds after
  /// the previous one closed (each stays open 1 s).
  private struct Session {
    var shown = 0
    var offeredStop = 0
    var suppressed = 0
  }

  /// `tapsStop`: the user taps "Stop Dialogs" as soon as it is offered (the loop's
  /// victim); otherwise always OK (the student who wants feedback).
  private func run(
    _ count: Int, gap: TimeInterval, tapsStop: Bool, limiter: inout DialogLimiter
  ) -> Session {
    var session = Session()
    var now = start
    for _ in 0..<count {
      switch limiter.decide(at: now) {
      case .suppress:
        session.suppressed += 1
      case .show:
        session.shown += 1
        now += 1
        limiter.dialogClosed(at: now)
      case .showWithStopOption:
        session.shown += 1
        session.offeredStop += 1
        now += 1
        if tapsStop { limiter.stopDialogs() }
        limiter.dialogClosed(at: now)
      }
      now += gap
    }
    return session
  }

  @Test("Alert loop: the stop button comes by the third dialog; one tap ends the loop")
  func loopCanBeLeft() {
    var limiter = DialogLimiter()
    let session = run(50, gap: 0.05, tapsStop: true, limiter: &limiter)
    #expect(session.shown == 3, "the third dialog offers Stop")
    #expect(session.suppressed == 47)
    #expect(limiter.isStopped)

    limiter.reset()
    let afterReload = limiter.decide(at: start + 1000)
    #expect(afterReload == .show, "reloading the note brings dialogs back")
  }

  @Test("A quiz answered quickly: every feedback dialog is shown while the user taps OK")
  func fastQuizKeepsFeedback() {
    var limiter = DialogLimiter()
    let session = run(30, gap: 0.3, tapsStop: false, limiter: &limiter)
    #expect(session.shown == 30)
    #expect(session.suppressed == 0, "nothing is dropped without the user's choice")
    #expect(session.offeredStop > 0, "fast answers look like a loop; the user decides")
    #expect(!limiter.isStopped)
  }

  @Test("A quiz at a normal pace never sees the stop button")
  func normalQuiz() {
    var limiter = DialogLimiter()
    let session = run(30, gap: 1.5, tapsStop: true, limiter: &limiter)
    #expect(session.shown == 30)
    #expect(session.offeredStop == 0)
  }

  @Test("A pause breaks a run of rapid dialogs")
  func pauseResetsTheRun() {
    var limiter = DialogLimiter()
    var now = start
    var decisions: [DialogDecision] = []
    for gap in [0.1, 0.1, 5, 0.1] {
      decisions.append(limiter.decide(at: now))
      limiter.dialogClosed(at: now + 1)
      now += 1 + gap
    }
    #expect(decisions == [.show, .show, .showWithStopOption, .show])
  }
}
