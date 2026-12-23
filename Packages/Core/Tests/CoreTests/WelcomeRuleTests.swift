import Core
import Testing

@Suite("Welcome rule")
struct WelcomeRuleTests {
  private func asks(
    before: Bool = false, notes: Int = 0, file: Bool = false, shares: Bool = false
  ) -> Bool {
    WelcomeRule.shouldAsk(
      wasAskedBefore: before, noteCount: notes, isOpeningFile: file, hasWaitingShares: shares)
  }

  @Test("Asked once, on an empty first launch")
  func firstLaunch() {
    #expect(asks())
    #expect(!asks(before: true))
  }

  @Test("Never in the way of a note")
  func notInTheWay() {
    #expect(!asks(notes: 1), "an existing library")
    #expect(!asks(file: true), "a file opened from WhatsApp")
    #expect(!asks(shares: true), "a shared note that is still waiting")
  }
}
