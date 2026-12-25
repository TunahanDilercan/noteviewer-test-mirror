import Foundation
import Testing

@testable import Core

@Suite("Feedback mail")
struct FeedbackMailTests {
  private func mail(to address: String) -> FeedbackMail {
    FeedbackMail(
      address: address, app: "Noteviewer 0.1.0 (7)", system: "iPadOS 26.1",
      device: "iPad16,3")
  }

  @Test("The app name's & does not cut the subject or the body")
  func ampersandSurvives() throws {
    let url = try #require(mail(to: "help@example.com").url)
    let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    let items = parts.queryItems ?? []
    #expect(parts.scheme == "mailto")
    #expect(parts.path == "help@example.com")
    #expect(items.map(\.name) == ["subject", "body"])
    #expect(items.first?.value == "Noteviewer 0.1.0 (7)")
    #expect(
      items.last?.value
        == "\r\n\r\n\r\nNoteviewer 0.1.0 (7)\r\niPadOS 26.1\r\niPad16,3")
  }

  @Test("Lines the user added come last, one per line")
  func addedReport() throws {
    let url = try #require(
      mail(to: "help@example.com").url(adding: "addedPasted: 2\nmissing mermaid: 1"))
    let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(
      parts.queryItems?.last?.value
        == "\r\n\r\n\r\nNoteviewer 0.1.0 (7)\r\niPadOS 26.1\r\niPad16,3\r\n\r\n"
        + "addedPasted: 2\r\nmissing mermaid: 1")
  }

  @Test("A plus in the address stays a plus")
  func plusAddress() throws {
    let url = try #require(mail(to: "help+beta@example.com").url)
    #expect(url.absoluteString.hasPrefix("mailto:help%2Bbeta@example.com?"))
  }

  @Test("No link without a usable address", arguments: ["", "help", "@example.com", "a@b@c"])
  func unusableAddress(address: String) {
    #expect(mail(to: address).url == nil)
  }
}
