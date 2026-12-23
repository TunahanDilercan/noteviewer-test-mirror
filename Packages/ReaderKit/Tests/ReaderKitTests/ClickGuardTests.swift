import Foundation
import Testing
import WebKit

@testable import ReaderKit

@MainActor
@Suite("ClickGuard")
struct ClickGuardTests {
  private func request(token: String, target: String) throws -> URL {
    var components = URLComponents()
    components.scheme = "note"
    components.host = "open-link"
    components.path = "/"
    components.queryItems = [
      URLQueryItem(name: "t", value: token), URLQueryItem(name: "u", value: target),
    ]
    return try #require(components.url)
  }

  @Test("A request names an outside target; anything else is not one")
  func parsing() throws {
    let tap = try #require(ClickGuard.Request(try request(token: "x", target: "https://a.b/c?d=1")))
    #expect(tap.target.absoluteString == "https://a.b/c?d=1")
    #expect(tap.token == "x")
    #expect(ClickGuard.Request(try request(token: "x", target: "javascript:alert(1)")) == nil)
    #expect(ClickGuard.Request(try request(token: "x", target: "note://other/")) == nil)
    #expect(ClickGuard.Request(try request(token: "", target: "https://a.b")) == nil)
    let note = NavigationPolicy.url(for: UUID())
    #expect(ClickGuard.Request(note) == nil)
    #expect(!ClickGuard.Request.isRequest(note))
    #expect(ClickGuard.Request.isRequest(try request(token: "", target: "")))
  }

  @Test("Only the current token opens a link, once; frames and guesses never do")
  func tokenWorksOnce() throws {
    let guardian = ClickGuard()
    let webView = WKWebView()
    let target = "https://example.com/article"

    #expect(
      guardian.target(
        ofRequest: try request(token: "guess", target: target), isMainFrame: true,
        in: webView) == nil, "no token before the page loaded")

    guardian.handOutToken(to: webView)
    let token = try #require(guardian.token)
    let tap = try request(token: token, target: target)
    #expect(guardian.target(ofRequest: tap, isMainFrame: false, in: webView) == nil, "frame")
    #expect(
      guardian.target(ofRequest: tap, isMainFrame: true, in: webView)?.absoluteString == target)
    #expect(guardian.target(ofRequest: tap, isMainFrame: true, in: webView) == nil, "used up")
    #expect(guardian.token != token, "a new token was handed out")

    guardian.forgetToken()
    #expect(guardian.token == nil, "a new document starts without one")
  }
}
