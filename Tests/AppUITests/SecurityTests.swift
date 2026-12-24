import XCTest

/// Dialog limits, end to end (`DialogLimiter`). Two cases that timing alone cannot tell
/// apart, so the user decides:
/// - `samples/malicious/alert-loop.html` reopens an alert as soon as it is closed. After a
///   few dialogs a "Stop Dialogs from This Note" button appears; one tap ends it. Which
///   dialog offers it depends on how fast the machine is (a gap over a second starts the
///   count again), so "by the third" is checked in Core with a fixed clock.
/// - `samples/corpus/en-quiz-inline.html` shows feedback after each answer. A student
///   who taps OK gets every feedback dialog, however fast they answer.
/// Network, forms and scripted navigation are checked in `MaliciousSampleTests`.
final class SecurityTests: XCTestCase {
  private static let stopDialogs = "Stop Dialogs from This Note"

  private static var samples: URL {
    URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "samples")
  }

  @MainActor
  func testAlertLoopCanBeLeft() throws {
    let app = try launch(importing: "malicious/alert-loop.html")

    XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 30), "the loop started")
    var shown = 0
    var isStopped = false
    while shown < 10, app.alerts.firstMatch.waitForExistence(timeout: 10) {
      shown += 1
      let stop = app.alerts.firstMatch.buttons[Self.stopDialogs]
      if stop.exists {
        stop.tap()
        isStopped = true
        break
      }
      app.alerts.firstMatch.buttons["OK"].tap()
    }
    XCTAssertTrue(isStopped, "Stop was offered within \(shown) dialogs")
    XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "no more dialogs")
    XCTAssertTrue(app.navigationBars["Alert Loop Probe"].exists, "the note is still open")

    // The user can leave: on iPhone back to the library, on iPad it is beside the note.
    if UIDevice.current.userInterfaceIdiom != .pad {
      app.navigationBars.buttons.element(boundBy: 0).tap()
    }
    XCTAssertTrue(app.buttons["library.add"].waitForExistence(timeout: 30))
  }

  @MainActor
  func testQuizAnsweredQuicklyKeepsEveryFeedback() throws {
    let app = try launch(importing: "corpus/en-quiz-inline.html")
    let answers = ["Carbon dioxide", "Oxygen", "Chloroplasts", "Mitochondria"]
    XCTAssertTrue(app.webViews.buttons[answers[0]].waitForExistence(timeout: 30))

    var feedback = 0
    for answer in answers + answers {
      app.webViews.buttons[answer].tap()
      let alert = app.alerts.firstMatch
      guard alert.waitForExistence(timeout: 20) else { break }
      let text = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined()
      if text.contains("Correct!") || text.contains("Not quite") { feedback += 1 }
      // The student wants feedback: OK, even when Stop is offered.
      alert.buttons["OK"].tap()
    }
    XCTAssertEqual(feedback, 8, "every answer got its feedback")
  }

  @MainActor
  private func launch(importing sample: String) throws -> XCUIApplication {
    let html = try String(contentsOf: Self.samples.appending(path: sample), encoding: .utf8)
    let app = XCUIApplication()
    app.launchArguments += [
      "-UITestInMemory", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UITestImportHTML", Data(html.utf8).base64EncodedString(),
    ]
    app.launch()
    return app
  }
}
