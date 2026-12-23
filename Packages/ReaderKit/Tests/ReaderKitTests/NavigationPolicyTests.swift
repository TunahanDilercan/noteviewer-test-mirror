import Foundation
import Testing

@testable import ReaderKit

@Suite("NavigationPolicy")
struct NavigationPolicyTests {
  let noteID = UUID()
  var policy: NavigationPolicy { NavigationPolicy(noteID: noteID) }

  private func url(_ string: String) throws -> URL {
    try #require(URL(string: string))
  }

  @Test("The note's own URL and in-page anchors load")
  func ownOrigin() throws {
    let index = NavigationPolicy.url(for: noteID)
    #expect(index.scheme == "note")
    #expect(policy.allows(index))
    #expect(try policy.allows(url(index.absoluteString + "#question-2")))
    #expect(try policy.allows(url("about:blank")))
  }

  @Test("Another note's origin is refused")
  func otherNote() {
    #expect(!policy.allows(NavigationPolicy.url(for: UUID())))
  }

  /// Outside links leave only through `ClickGuard`, never through a navigation.
  @Test(
    "Outside pages and dangerous document schemes are refused",
    arguments: [
      "https://example.com/page", "http://example.com", "mailto:teacher@example.com",
      "tel:112", "data:text/html,<p>x</p>", "javascript:alert(1)", "file:///etc/hosts",
      "about:srcdoc",
    ]
  )
  func refused(_ string: String) throws {
    #expect(try !policy.allows(url(string)))
  }

  @Test("Missing URLs are refused")
  func missing() {
    #expect(!policy.allows(nil))
  }
}
