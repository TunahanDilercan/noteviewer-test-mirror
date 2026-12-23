import Testing

@testable import Persistence

@Suite("PersistenceInfo")
struct PersistenceInfoTests {
  @Test("Store and note format versions start at 1")
  func versions() {
    #expect(PersistenceInfo.schemaVersion == 1)
    #expect(PersistenceInfo.noteFormatVersion == 1)
  }
}
