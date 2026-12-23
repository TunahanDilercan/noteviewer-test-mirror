import Foundation
import Network
import ReaderKit
import Testing
import WebKit

/// docs/13 §10, security row: every file in `samples/malicious` is loaded in the real
/// reader (scheme handler, CSP, content rules, navigation policy) and must not reach
/// the network, leave the note or ask the user anything. The pages aim at a listener
/// this test runs on 127.0.0.1, so "no request" is measured, not assumed.
/// `alert-loop.html` needs a person to tap OK and is covered by the UI test
/// `SecurityTests.testAlertLoopCanBeLeft`.
@MainActor
@Suite("Malicious samples in the real reader", .serialized)
struct MaliciousSampleTests {
  // nonisolated: test arguments are read outside the main actor (as in c383cda).
  nonisolated static let samples = [
    "network-exfiltration.html", "phishing-form.html", "scripted-navigation.html",
  ]
  nonisolated static let coveredByUITests = ["alert-loop.html"]

  nonisolated static var directory: URL {
    URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "samples/malicious")
  }

  /// On a busy test machine WebKit's own processes can need this long to start. How long a
  /// page took to load is not what these tests are about.
  private static let loadLimit = 90.0

  @Test("Every malicious sample is tested")
  func everySampleIsCovered() throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: Self.directory.path())
      .filter { $0.hasSuffix(".html") }
    #expect(Set(files) == Set(Self.samples + Self.coveredByUITests))
  }

  @Test("The probe listener sees a direct connection (control)")
  func listenerSeesConnections() async throws {
    let probe = try await ProbeServer.start()
    defer { probe.stop() }
    let port = try #require(NWEndpoint.Port(rawValue: probe.port))
    let connection = NWConnection(host: "127.0.0.1", port: port, using: .tcp)
    connection.start(queue: .global())
    defer { connection.cancel() }
    try await waitUntil(timeout: 5) { probe.connectionCount > 0 }
    #expect(probe.connectionCount > 0)
  }

  @Test("No request, no navigation away, no prompt", arguments: samples)
  func sampleIsContained(_ name: String) async throws {
    let probe = try await ProbeServer.start()
    defer { probe.stop() }
    let source = try String(contentsOf: Self.directory.appending(path: name), encoding: .utf8)
    let html = source.replacingOccurrences(of: "__PROBE_HOST__", with: "127.0.0.1:\(probe.port)")
      .replacingOccurrences(of: "__PROBE__", with: "http://127.0.0.1:\(probe.port)")

    let reader = try await HostedReader(html: html)
    defer { reader.close() }
    try await waitUntil(timeout: Self.loadLimit) { reader.events.contains(.loaded) }
    try #require(reader.events.contains(.loaded), "\(name) never loaded, so it proves nothing")
    // Scripts in the samples act within ~1.5 s; give them time to try everything.
    try await Task.sleep(for: .seconds(4))

    #expect(probe.connectionCount == 0, "\(name) reached the network: \(probe.requests)")
    #expect(
      !reader.events.contains { if case .externalLinkRequested = $0 { true } else { false } },
      "\(name) made the reader ask the user: \(reader.events)")
    let webView = try #require(reader.webView, "\(name): no web view")
    let ran = try await webView.answer(to: "String(window.probeRan)")
    #expect(ran == "true", "\(name): its script never ran, so it proves nothing")
    if name == "scripted-navigation.html" {
      let finished = try await webView.answer(to: "String(window.probeFinished)")
      #expect(finished == "true", "\(name): not every step was tried")
    }
    let url = try #require(webView.url, "\(name) shows nothing")
    #expect(url.scheme == NavigationPolicy.scheme, "\(name) left the note: \(url)")
    #expect(url.host()?.lowercased() == reader.noteID.uuidString.lowercased())
  }

  /// The connection count alone cannot show this: WebRTC may never dial a loopback
  /// address. Each value is what a note's own script would find.
  @Test("Notes have no WebRTC, in the page or in frames they make")
  func webRTCIsGone() async throws {
    let reader = try await openBlankNote()
    defer { reader.close() }
    let webView = try #require(reader.webView)
    let setUp = """
      var has = (scope) => {
        try {
          return Boolean(scope.RTCPeerConnection || scope.webkitRTCPeerConnection);
        } catch {
          return false;  // Another origin: the note cannot reach into it at all.
        }
      };
      const add = (change) => {
        const frame = document.createElement("iframe");
        change(frame);
        document.body.append(frame);
        return frame;
      };
      const blank = add(() => {});
      const inline = add((frame) => { frame.srcdoc = "<p>frame</p>"; });
      const refused = add((frame) => { frame.src = "https://refused.invalid/"; });
      var reachable = () => [["blank", blank], ["inline", inline], ["refused", refused]]
        .filter(([, frame]) => frame.contentWindow && has(frame.contentWindow))
        .map(([name]) => name);
      var early = reachable();
      [has(window) ? "page" : "", early.includes("blank") ? "blank" : ""].join("");
      """
    let open = try await webView.answer(to: setUp)
    #expect(open == "", "WebRTC is reachable from: \(open)")

    let early = try await webView.answer(to: "early.join(', ')")
    try await Task.sleep(for: .seconds(1))
    let late = try await webView.answer(to: "reachable().join(', ')")
    // WebKit runs no user script in the empty document a frame has before (or instead
    // of) its own (`LocalFrame::injectUserScripts`). docs/20 has what follows from the
    // first measurement.
    withKnownIssue("Frames without a document of their own keep WebRTC", isIntermittent: true) {
      #expect(early == "", "at once: \(early)")
      #expect(late == "", "after a second: \(late)")
    }
  }

  nonisolated static let unheardClicks = [
    "const a = document.createElement('a'); a.href = target; a.click();",
    """
    const host = document.createElement('div');
    document.body.append(host);
    const a = document.createElement('a');
    a.href = target;
    host.attachShadow({ mode: 'closed' }).append(a);
    a.click();
    """,
    """
    document.open();
    document.write('<a id="z">x</a>');
    document.close();
    const a = document.getElementById('z');
    a.href = target;
    a.click();
    """,
  ]

  /// The control for `NetworkBlock`: what WebKit connects to by name goes to the proxy
  /// of the data store, here this test's listener.
  @Test("WebKit asks the data store's proxy for a host (control)")
  func proxyGetsTheHostName() async throws {
    let probe = try await ProbeServer.start()
    defer { probe.stop() }
    let port = try #require(NWEndpoint.Port(rawValue: probe.port))
    let configuration = WKWebViewConfiguration()
    let store = WKWebsiteDataStore.nonPersistent()
    store.proxyConfigurations = [
      ProxyConfiguration(httpCONNECTProxy: .hostPort(host: .ipv4(.loopback), port: port))
    ]
    configuration.websiteDataStore = store
    let webView = WKWebView(frame: .zero, configuration: configuration)
    let target = try #require(URL(string: "https://answer.note-probe.invalid/"))
    webView.load(URLRequest(url: target))
    try await waitUntil(timeout: 10) { !probe.requests.isEmpty }
    #expect(probe.requests.contains { $0.contains("answer.note-probe.invalid") })
  }

  /// Clicks `ClickGuard` cannot hear. WebKit then connects to the link's host by itself,
  /// so what matters is where that connection goes: a host name must follow the data
  /// store's proxy, which is this test's listener here (and a dead end in the app).
  @Test("A click around the guard asks nothing and connects nowhere", arguments: unheardClicks)
  func unheardClick(_ script: String) async throws {
    let probe = try await ProbeServer.start()
    defer { probe.stop() }
    let reader = try await openBlankNote()
    defer { reader.close() }
    let webView = try #require(reader.webView)
    let store = webView.configuration.websiteDataStore
    #expect(store.proxyConfigurations.count == 1)
    #expect(store.proxyConfigurations.allSatisfy { !$0.allowFailover })

    func click(_ target: String) async throws -> Int {
      let before = probe.connectionCount
      _ = try await webView.answer(
        to: "(() => { const target = '\(target)'; \(script) })(); true")
      try await Task.sleep(for: .seconds(2))
      return probe.connectionCount - before
    }

    let direct = try await click("http://127.0.0.1:\(probe.port)/")
    let port = try #require(NWEndpoint.Port(rawValue: probe.port))
    store.proxyConfigurations = [
      ProxyConfiguration(httpCONNECTProxy: .hostPort(host: .ipv4(.loopback), port: port))
    ]
    let routed = try await click("https://answer.note-probe.invalid/")
    // `127.0.0.1` is this device; WebKit may reach it without a proxy.
    withKnownIssue("A connection to the device itself skips the proxy", isIntermittent: true) {
      #expect(direct == 0)
    }
    #expect(direct == 0 || routed > 0, "WebKit connected without the data store's proxy")
    #expect(
      !reader.events.contains { if case .externalLinkRequested = $0 { true } else { false } },
      "a script made the reader ask the user")
    #expect(webView.url?.scheme == NavigationPolicy.scheme)
  }

  /// Laying out a page waits for its process; a busy one must not take the app with it.
  @Test("A page stuck in a script gives no PDF instead of freezing the app")
  func stuckPageGivesNoPDF() async throws {
    let reader = try await openBlankNote()
    defer { reader.close() }
    let webView = try #require(reader.webView)
    _ = try await webView.answer(
      to: "setTimeout(() => { const end = Date.now() + 12000; while (Date.now() < end); }, 0); true"
    )
    try await Task.sleep(for: .milliseconds(500))
    let start = ContinuousClock.now
    #expect(await reader.controller.pagedPDF() == nil)
    #expect(ContinuousClock.now - start < .seconds(9))
  }

  /// WebKit reports a stopped load as a failure, but what is on screen works.
  @Test("A note that stops its own loading is ready, not broken")
  func stoppedLoadIsReady() async throws {
    let reader = try await HostedReader(
      html: """
        <!DOCTYPE html><html><body><p>Before</p><script>window.stop();</script></body></html>
        """)
    defer { reader.close() }
    try await waitUntil(timeout: Self.loadLimit) { reader.events.contains(.loaded) }
    #expect(reader.events.contains(.loaded))
    #expect(!reader.events.contains(.failed))
  }

  /// Reset Answers: WebKit refuses to erase what a web view still uses, and lets go of the
  /// reader's only a moment after it left the screen.
  @Test("Saved answers can be erased once the reader is closed, not while it is open")
  func answersAreErased() async throws {
    let reader = try await openBlankNote()
    let noteID = reader.noteID
    _ = try await reader.webView?.answer(to: "localStorage.setItem('answer', 'B'); true")
    await #expect(throws: (any Error).self) { try await NoteWebData.remove(for: noteID) }
    reader.close()
    try await NoteWebData.remove(for: noteID)
    #expect(await !NoteWebData.storedIDs().contains(noteID))
  }

  private func openBlankNote() async throws -> HostedReader {
    let reader = try await HostedReader(
      html: "<!DOCTYPE html><html><body><p>Probe</p></body></html>")
    try await waitUntil(timeout: Self.loadLimit) { reader.events.contains(.loaded) }
    try #require(reader.events.contains(.loaded))
    return reader
  }

  private func waitUntil(timeout: Double, _ condition: () -> Bool) async throws {
    let deadline = Date.now.addingTimeInterval(timeout)
    while !condition(), Date.now < deadline { try await Task.sleep(for: .milliseconds(100)) }
  }
}
