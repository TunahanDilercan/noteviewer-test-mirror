import Foundation
import Testing
import UIKit
import WebKit

/// The page goes on to the bottom edge of the screen, and nothing on it is lost there.
@MainActor
@Suite("Reader: bottom edge", .serialized)
struct ReaderEdgeTests {
  private static let page = """
    <!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Edge</title>
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <style>body{margin:0;background:#7a3b1e;color:#fff}p{margin:0;height:3000px}
    #bar{position:fixed;left:0;right:0;bottom:0;height:40px;background:#0b6e63}</style></head>
    <body><p>Start</p><div id="last">The end</div><div id="bar">Bar</div></body></html>
    """

  private func open() async throws -> HostedReader {
    let reader = try await HostedReader(html: Self.page)
    let limit = ContinuousClock.now + .seconds(30)
    while !reader.events.contains(.loaded), ContinuousClock.now < limit {
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(reader.events.contains(.loaded))
    try await Task.sleep(for: .milliseconds(500))
    return reader
  }

  @Test("The page covers the bottom of the window")
  func reachesTheEdge() async throws {
    let reader = try await open()
    defer { reader.close() }
    let webView = try #require(reader.webView)
    let window = try #require(webView.window)
    let frame = webView.convert(webView.bounds, to: window)
    #expect(abs(frame.maxY - window.bounds.maxY) < 1, "no strip of another colour below the page")
    let inset = webView.scrollView.adjustedContentInset.bottom
    #expect(abs(inset - window.safeAreaInsets.bottom) < 1, "the end can be scrolled into view")
    try await attachPicture(of: webView, named: "reader-edge.png")
  }

  @Test("The last line and a fixed bar stay above the home indicator")
  func nothingIsCovered() async throws {
    let reader = try await open()
    defer { reader.close() }
    let webView = try #require(reader.webView)
    let scrollView = webView.scrollView
    let end =
      scrollView.contentSize.height + scrollView.adjustedContentInset.bottom
      - scrollView.bounds.height
    #expect(end > 1000, "a page longer than the screen")
    #expect(reader.controller.restoreScroll(to: Double(end)) == .reached, "the end is a place too")
    try await Task.sleep(for: .milliseconds(700))
    let clear = webView.bounds.height - webView.safeAreaInsets.bottom + 1
    for id in ["last", "bar"] {
      let answer = try await webView.answer(
        to: "document.getElementById('\(id)').getBoundingClientRect().bottom")
      let bottom = try #require(Double(answer))
      #expect(CGFloat(bottom) <= clear, "\(id) ends at \(bottom), covered from \(clear)")
    }
  }
}
