import Foundation
import Testing

@testable import HTMLAIViewer

/// The question before a link opens shows where it goes and what it carries.
@Suite("External link question")
struct ExternalLinkTextTests {
  private func message(_ address: String) throws -> String {
    ExternalLinkText.message(for: try #require(URL(string: address)))
  }

  @Test("A plain site is named only", arguments: ["https://example.com", "https://example.com/"])
  func plain(address: String) throws {
    #expect(try !message(address).contains("https"))
    #expect(try message(address).contains("example.com"))
  }

  @Test(
    "An address that can carry something is shown",
    arguments: [
      "https://example.com/r?answers=ABBA", "https://example.com/ABBA",
      "https://example.com?answers=ABBA", "https://example.com/#ABBA", "https://ABBA@example.com/",
      "mailto:a@example.com?body=ABBA",
    ])
  func carrying(address: String) throws {
    #expect(try message(address).contains("ABBA"))
  }

  @Test("A long address keeps its start and its end")
  func long() throws {
    let address = "https://example.com/start" + String(repeating: "x", count: 5_000) + "end"
    let shown = ExternalLinkText.shortened(address)
    #expect(shown.count <= 301)
    #expect(shown.hasPrefix("https://example.com/start") && shown.hasSuffix("end"))
    #expect(shown.contains("…"))
  }
}
