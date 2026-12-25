import Foundation
import PDFKit
import Testing
import UIKit
import WebKit

/// The showcase heart in the app's own reader: it turns, a tap finds the right part, and
/// the writing pages show it. Pictures are attached to look at.
@MainActor
@Suite("Heart note", .serialized)
struct HeartNoteTests {
  private func log(_ text: String) {
    FileHandle.standardOutput.write(Data("HEART | \(text)\n".utf8))
  }

  private func open() async throws -> HostedReader {
    let url = try #require(
      Bundle(for: BundleMark.self).url(forResource: "11-kalp-3b", withExtension: "html"))
    let reader = try await HostedReader(html: String(contentsOf: url, encoding: .utf8))
    let limit = ContinuousClock.now + .seconds(30)
    while !reader.events.contains(.loaded), ContinuousClock.now < limit {
      try await Task.sleep(for: .milliseconds(50))
    }
    // It turns to its front once, and gets the pictures of the cut view.
    try await Task.sleep(for: .seconds(4))
    return reader
  }

  /// Taps a grid of points and compares the name shown with the part drawn there.
  private static let tapEverywhere = """
    (() => {
      const heart = document.querySelector('#kalp');
      const box = heart.getBoundingClientRect();
      let taps = 0;
      const names = new Set();
      for (let y = 6; y < box.height; y += 14) for (let x = 6; x < box.width; x += 14) {
        const part = kalpParca(x, y);
        if (!part) continue;
        for (const type of ['pointerdown', 'pointerup']) heart.dispatchEvent(new PointerEvent(
          type, { clientX: box.left + x, clientY: box.top + y, bubbles: true, pointerId: 1 }));
        taps++;
        names.add(part + '=' + document.querySelector('#bilgi h2').textContent);
      }
      return [taps, names.size, new Set([...names].map(n => n.split('=')[0])).size].join();
    })()
    """

  @Test("Every tap names the part under it, outside and in the cut view")
  func taps() async throws {
    let reader = try await open()
    defer { reader.close() }
    let webView = try #require(reader.webView)
    for view in ["outside", "cut"] {
      if view == "cut" {
        _ = try await webView.answer(to: "document.querySelector('#kesit').click()")
        try await Task.sleep(for: .seconds(1.5))
      }
      let numbers = try await webView.answer(to: Self.tapEverywhere).split(separator: ",")
        .compactMap { Int($0) }
      log("\(view) | taps, pairs, parts \(numbers)")
      #expect(numbers.count == 3 && numbers[0] >= 30, "\(view): enough points on the heart")
      #expect(numbers.count == 3 && numbers[1] == numbers[2], "\(view): one name for a part")
      try await attachPicture(of: webView, named: "heart-\(view).png")
    }
  }

  @Test("The writing pages show the cut heart in colour")
  func writingPages() async throws {
    let reader = try await open()
    defer { reader.close() }
    let webView = try #require(reader.webView)
    _ = try await webView.answer(to: "document.querySelector('#kesit').click()")
    try await Task.sleep(for: .seconds(1.5))
    let data = try #require(await reader.controller.pagedPDF(paper: .a4))
    let document = try #require(PDFDocument(data: data))
    let page = try #require(document.page(at: 0))
    let red = try PagePixels(page).rows { $0 > 120 && $1 < 110 && $2 < 110 }
    log("pages \(document.pageCount) | rows with heart red \(red) | \(data.count) bytes")
    #expect(red > 100, "the heart is on the first page")
    for index in 0..<min(2, document.pageCount) {
      let picture = document.page(at: index)?
        .thumbnail(of: CGSize(width: 1190, height: 1684), for: .mediaBox).pngData()
      Attachment.record(try #require(picture), named: "heart-page-\(index + 1).png")
    }
  }

  @Test("It turns without stutter")
  func turning() async throws {
    let reader = try await open()
    defer { reader.close() }
    let webView = try #require(reader.webView)
    _ = try await webView.answer(
      to: """
        window.turned = '';
        (async () => {
          const button = document.querySelector('#saga');
          const next = () => new Promise(done => requestAnimationFrame(done));
          await next();
          let last = performance.now();
          const times = [];
          for (let turn = 0; turn < 72; turn++) {
            button.click();
            const now = await next();
            times.push(now - last);
            last = now;
          }
          times.sort((a, b) => a - b);
          window.turned = [times[36], times[68], times[71]].map(Math.round).join();
        })();
        ''
        """)
    var answer = ""
    let limit = ContinuousClock.now + .seconds(20)
    while answer.isEmpty, ContinuousClock.now < limit {
      try await Task.sleep(for: .milliseconds(200))
      answer = try await webView.answer(to: "window.turned")
    }
    log("ms between pictures: median, 95 %, longest \(answer)")
    let times = answer.split(separator: ",").compactMap { Int($0) }
    // The simulator draws without a graphics chip; a device is measured by hand (P4).
    #expect(times.count == 3 && times[0] <= 50)
  }

  private func attachPicture(of webView: WKWebView, named name: String) async throws {
    let picture = try await webView.takeSnapshot(configuration: nil)
    Attachment.record(try #require(picture.pngData()), named: name)
  }
}

private final class BundleMark {}
