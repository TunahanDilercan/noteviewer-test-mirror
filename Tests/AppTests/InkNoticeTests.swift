import Core
import Testing

@testable import HTMLAIViewer

@MainActor
@Suite("Notice while writing")
struct InkNoticeTests {
  typealias Kind = InkNotice.Kind

  @Test("Follows the save, and does not blink while a save is running")
  func followsSaveState() {
    #expect(Kind.next(after: nil, state: .saving) == nil)
    #expect(Kind.next(after: nil, state: .failed) == .notSaved)
    #expect(Kind.next(after: .notSaved, state: .saving) == .notSaved)
    #expect(Kind.next(after: .notSaved, state: .saved) == nil)
    #expect(Kind.next(after: nil, state: .conflict) == .conflict)
    #expect(Kind.next(after: .conflict, state: .saving) == .conflict)
    #expect(Kind.next(after: .conflict, state: .failed) == .notSaved)
    #expect(Kind.next(after: .conflict, state: .idle) == nil)
  }
}
