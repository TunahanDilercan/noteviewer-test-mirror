import Testing

@testable import Core

@Suite("CoreInfo")
struct CoreInfoTests {
  @Test("Format version starts at 1")
  func formatVersion() {
    #expect(CoreInfo.formatVersion == 1)
  }
}
