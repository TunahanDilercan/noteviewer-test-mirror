import Network
import XCTest

/// An outside link opens only when the user chooses Open (docs/13 §8 red line 3).
///
/// The link points at a listener this test runs on `127.0.0.1`, which counts every
/// connection. The link is tapped for real (XCUITest touches are trusted events, like a
/// finger). Measured: no connection while "Open this link?" is on screen, none after
/// Cancel, and after Open the system is asked to open the link exactly once (recorded by
/// the app instead of leaving it, `-UITestRecordOpenedLinks`). Links within the note
/// keep working without a question.
final class ExternalLinkTests: XCTestCase {
  /// How long the test watches for a connection that must not come.
  private static let quietPeriod: TimeInterval = 4

  @MainActor
  func testOutsideLinkOpensOnlyAfterTheUserChoosesOpen() throws {
    let listener = try Listener()
    defer { listener.stop() }
    let target = "http://127.0.0.1:\(listener.port)/tapped-link"
    let app = launch(importing: Self.page(linkingTo: target))
    let web = app.webViews.firstMatch
    XCTAssertTrue(web.staticTexts["Link probe ready"].waitForExistence(timeout: 30))

    // A link within the note: no question, the note scrolls to its section.
    web.links["Jump to part 2"].tap()
    XCTAssertTrue(
      waitUntil(timeout: 20) { web.staticTexts["Part 2 reached"].isHittable }, "in-note link")
    XCTAssertFalse(app.staticTexts["Open this link?"].exists)
    web.links["Back to top"].tap()

    // Tap the outside link: the question opens, nothing connects while it is shown.
    let prompt = app.staticTexts["Open this link?"]
    let link = web.links["Read the article"]
    XCTAssertTrue(link.waitForExistence(timeout: 30))
    link.tap()
    XCTAssertTrue(prompt.waitForExistence(timeout: 30), "a tap asks first")
    XCTAssertTrue(listener.staysQuiet(for: Self.quietPeriod), "connected while asking")

    // Cancel: still nothing, and nothing handed to the system.
    cancel(app)
    XCTAssertTrue(waitUntil(timeout: 20) { !prompt.exists }, "question closes")
    XCTAssertTrue(listener.staysQuiet(for: Self.quietPeriod), "connected after Cancel")
    XCTAssertEqual(openedLinks(app), "", "Cancel never opens the link")

    // Open: the system gets the link exactly once.
    link.tap()
    XCTAssertTrue(prompt.waitForExistence(timeout: 30))
    app.buttons["Open"].firstMatch.tap()
    XCTAssertTrue(waitUntil(timeout: 20) { self.openedLinks(app) == target }, "opened once")
    XCTAssertTrue(listener.staysQuiet(for: 1), "the reader itself never loads it")
    XCTAssertEqual(openedLinks(app), target, "exactly one open call")
    XCTAssertEqual(listener.connections, 0)
  }

  // MARK: - Helpers

  private static func page(linkingTo target: String) -> String {
    """
    <!DOCTYPE html><html><head><title>Link Probe</title></head><body>
    <p id="top">Link probe ready</p>
    <p><a href="\(target)">Read the article</a></p>
    <p><a href="#part2">Jump to part 2</a></p>
    <div style="height: 3000px"></div>
    <p id="part2">Part 2 reached</p>
    <p><a href="#top">Back to top</a></p>
    </body></html>
    """
  }

  /// On iPhone the question has a Cancel button; on iPad it is a popover closed by
  /// tapping outside it.
  @MainActor
  private func cancel(_ app: XCUIApplication) {
    let cancel = app.buttons["Cancel"].firstMatch
    if cancel.exists {
      cancel.tap()
    } else {
      app.otherElements["PopoverDismissRegion"].firstMatch.tap()
    }
  }

  @MainActor
  private func openedLinks(_ app: XCUIApplication) -> String {
    let probe = app.otherElements["reader.openedLinks"].firstMatch
    guard probe.waitForExistence(timeout: 5) else { return "(no probe)" }
    return probe.value as? String ?? ""
  }

  @MainActor
  private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
    Poll.until(timeout: timeout, condition)
  }

  @MainActor
  private func launch(importing html: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-UITestRecordOpenedLinks", "-AppleLanguages", "(en)",
      "-AppleLocale", "en_US", "-UITestImportHTML", Data(html.utf8).base64EncodedString(),
    ]
    app.launch()
    return app
  }
}

/// A TCP listener on the loopback interface that counts connections. The simulator
/// shares the Mac's network stack, so the app reaches it at `127.0.0.1`.
private final class Listener: @unchecked Sendable {
  private let listener: NWListener
  private let lock = NSLock()
  private var count = 0

  init() throws {
    let parameters = NWParameters.tcp
    parameters.requiredInterfaceType = .loopback
    listener = try NWListener(using: parameters, on: .any)
    listener.newConnectionHandler = { [self] connection in
      lock.withLock { count += 1 }
      connection.cancel()
    }
    listener.start(queue: .global())
    let started = Poll.until(timeout: 10) { [listener] in
      if case .ready = listener.state, listener.port != nil { return true }
      return false
    }
    // A security measurement that cannot listen fails; it is never skipped.
    guard started else { throw NotStarted() }
  }

  struct NotStarted: Error {}

  var port: UInt16 { listener.port?.rawValue ?? 0 }
  var connections: Int { lock.withLock { count } }

  /// True when no connection arrives within `seconds` (proving an absence needs a wait).
  func staysQuiet(for seconds: TimeInterval) -> Bool {
    !Poll.until(timeout: seconds) { connections > 0 }
  }

  func stop() { listener.cancel() }
}

/// Checks `condition` every 0.2 s while the run loop keeps going (UI updates, listener
/// callbacks), until it holds or `timeout` passes.
private enum Poll {
  static func until(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
    let deadline = Date.now.addingTimeInterval(timeout)
    while Date.now < deadline {
      if condition() { return true }
      RunLoop.current.run(until: Date.now.addingTimeInterval(0.2))
    }
    return condition()
  }
}
