import Testing

@testable import DesignSystem

@Suite("Tokens")
struct TokensTests {
  @Test("Spacing scale is strictly increasing")
  func spacingIncreases() {
    let scale = [
      Spacing.xxs, Spacing.xs, Spacing.s, Spacing.m, Spacing.l, Spacing.xl, Spacing.xxl,
    ]
    #expect(zip(scale, scale.dropFirst()).allSatisfy { $0 < $1 })
  }

  @Test("Touch target meets the 44 pt minimum")
  func tapTarget() {
    #expect(Metrics.minTapTarget >= 44)
  }
}
