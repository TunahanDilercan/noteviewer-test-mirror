import XCTest

/// What App Review is told to do (docs/29 §4), step by step, on the real library and without
/// any test switch. `test_release.sh` runs it on the build that goes to the store.
final class ReviewPathTests: XCTestCase {
  private static let sample = "The Water Cycle"
  /// Longer than the few strokes and the system sheet need on a busy Mac.
  private static let patience: TimeInterval = 60

  @MainActor
  func testStepsOfTheReviewNotes() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()

    // 1. Skip the questions. Only a fresh install asks them.
    let skip = app.buttons["welcome.skip"]
    if skip.waitForExistence(timeout: Self.patience / 2) {
      picture(of: app, "review-1-questions")
      skip.tap()
      XCTAssertTrue(skip.waitForNonExistence(timeout: Self.patience))
    }
    #if !DEBUG
    expectNothingForSale(in: app)
    #endif

    answerQuiz(in: app)

    // 3. Write on it.
    let page = startWriting(in: app)
    XCTAssertTrue(app.buttons["ink.undo"].waitForExistence(timeout: Self.patience))
    drawStroke(on: page)
    XCTAssertTrue(
      app.buttons["ink.undo"].waitUntilEnabled(timeout: Self.patience), "the finger wrote")
    picture(of: app, "review-3-writing")

    // 4. Closed and started again, the note opens with the writing.
    app.terminate()
    app.launch()
    let row = app.cells.staticTexts[Self.sample].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: Self.patience))
    let mark = app.cells.containing(.staticText, identifier: Self.sample).firstMatch
      .descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "Has handwriting")).firstMatch
    XCTAssertTrue(mark.waitForExistence(timeout: Self.patience), "marked in the library")
    row.tap()
    XCTAssertTrue(app.writeMode.waitUntilSelected(timeout: Self.patience), "opens with the writing")
    picture(of: app, "review-4-reopened")

    sharePDF(in: app)
  }

  /// 2. The sample note, and an answer to its quiz.
  @MainActor
  private func answerQuiz(in app: XCUIApplication) {
    openSample(in: app)
    let answer = app.webViews.buttons["Tiny water droplets"]
    XCTAssertTrue(answer.waitForExistence(timeout: Self.patience))
    scroll(to: answer, in: app)
    answer.tap()
    let reply = app.webViews.staticTexts.matching(
      NSPredicate(format: "label CONTAINS %@", "Correct!"))
    XCTAssertTrue(reply.firstMatch.waitForExistence(timeout: Self.patience), "the note responds")
    picture(of: app, "review-2-answer")
  }

  /// 5. The PDF with the handwriting. In the bar on iPad, in More on iPhone.
  @MainActor
  private func sharePDF(in app: XCUIApplication) {
    let share = app.buttons["ink.shareMarked"]
    if !share.waitForExistence(timeout: 5) { app.buttons["reader.more"].firstMatch.tap() }
    XCTAssertTrue(share.waitForExistence(timeout: Self.patience))
    share.tap()
    XCTAssertTrue(
      app.otherElements["ActivityListView"].firstMatch.waitForExistence(timeout: Self.patience),
      "the system's share sheet")
    XCTAssertFalse(app.alerts.firstMatch.exists)
    picture(of: app, "review-5-share")
  }

  /// The review notes say that nothing is sold: no way to the Pro screen may be left.
  @MainActor
  private func expectNothingForSale(in app: XCUIApplication) {
    let more = app.buttons["library.more"].firstMatch
    XCTAssertTrue(more.waitForExistence(timeout: Self.patience))
    more.tap()
    XCTAssertTrue(app.buttons["library.menuSupport"].waitForExistence(timeout: Self.patience))
    XCTAssertFalse(app.buttons["library.pro"].exists, "nothing is sold in this version")
    picture(of: app, "review-1-menu")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
    XCTAssertTrue(app.buttons["library.menuSupport"].waitForNonExistence(timeout: Self.patience))
  }

  @MainActor
  private func openSample(in app: XCUIApplication) {
    let first = app.buttons["library.trySample"].firstMatch
    if first.waitForExistence(timeout: 10) {
      first.tap()
    } else {
      app.buttons["library.add"].firstMatch.tap()
      let item = app.buttons["library.menuSample"].firstMatch
      XCTAssertTrue(item.waitForExistence(timeout: Self.patience))
      XCTAssertTrue(app.buttons["library.menuHeart"].exists)
      #if !DEBUG
      XCTAssertFalse(app.buttons["library.menuTrial"].exists, "Turkish notes for testers")
      #endif
      item.tap()
    }
    XCTAssertTrue(app.navigationBars[Self.sample].waitForExistence(timeout: Self.patience))
  }

  /// The tip that points at the switch may take the first tap, as it would from a person.
  @MainActor
  private func startWriting(in app: XCUIApplication) -> XCUIElement {
    let page = app.descendants(matching: .any)["ink.document"].firstMatch
    XCTAssertTrue(app.writeMode.waitUntilEnabled(timeout: Self.patience))
    app.writeMode.tap()
    if !page.waitForExistence(timeout: 15) {
      picture(of: app, "review-3-second-tap")
      app.writeMode.tap()
    }
    XCTAssertTrue(page.waitForExistence(timeout: Self.patience), "the writing screen")
    return page
  }

  @MainActor
  private func scroll(to element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<12 where !element.isHittable { app.webViews.firstMatch.swipeUp() }
    XCTAssertTrue(element.isHittable)
  }

  @MainActor
  private func drawStroke(on page: XCUIElement) {
    let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
    let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.35))
    start.press(forDuration: 0.05, thenDragTo: end)
  }

  @MainActor
  private func picture(of app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
