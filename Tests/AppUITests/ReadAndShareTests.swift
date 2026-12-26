import XCTest

/// "Open a note → read → send it to a friend → find it again later" on iPhone and iPad
/// (docs/14, 3 December decision). Sending to a real second device is a manual pilot.
final class ReadAndShareTests: XCTestCase {
  private static let longPage: String = {
    let sections = (1...40).map { index in
      "<h2>Section \(index)</h2><p>"
        + String(repeating: "Water moves between the sea, the air and the land. ", count: 6)
        + "</p>"
    }
    return "<!DOCTYPE html><html><head><title>Long Probe</title></head><body>"
      + sections.joined() + "</body></html>"
  }()

  /// Explore Sample Note shows the water cycle diagram; exploring again does not add a
  /// second copy to the library.
  @MainActor
  func testSampleShowsDiagramAndIsNotDuplicated() throws {
    let app = launch()
    let sample = app.buttons["library.trySample"]
    XCTAssertTrue(sample.waitForExistence(timeout: 30))
    sample.tap()
    let diagram = app.webViews.images.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Diagram of the water cycle")
    ).firstMatch
    XCTAssertTrue(diagram.waitForExistence(timeout: 30), "sample diagram")

    showLibrary(in: app)
    app.buttons["library.add"].tap()
    app.buttons["library.menuSample"].tap()
    XCTAssertTrue(diagram.waitForExistence(timeout: 30))
    showLibrary(in: app)
    XCTAssertEqual(app.cells.staticTexts.matching(identifier: "The Water Cycle").count, 1)
  }

  /// The second sample is the 3D heart: it opens from the Add menu and answers a tap.
  @MainActor
  func testHeartOpensFromTheAddMenuAndAnswersATap() throws {
    let app = launch()
    app.buttons["library.add"].tap()
    let heart = app.buttons["library.menuHeart"]
    XCTAssertTrue(heart.waitForExistence(timeout: 30))
    XCTAssertEqual(heart.label, "The heart")
    heart.tap()
    // A button that stays pressed: iOS 26 calls it a button, iOS 27 a switch.
    let cut = app.webViews.descendants(matching: .any)
      .matching(
        NSPredicate(
          format: "label == %@ AND elementType IN %@", "Cut open",
          [XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.switch.rawValue])
      ).firstMatch
    XCTAssertTrue(cut.waitForExistence(timeout: 60), "the heart note")
    cut.tap()
    let names = XCTAttachment(screenshot: app.screenshot())
    names.name = "heart-cut-open"
    names.lifetime = .keepAlways
    add(names)
    showLibrary(in: app)
    XCTAssertEqual(app.cells.staticTexts.matching(identifier: "The heart").count, 1)
  }

  /// Builds for testers carry nine more notes, in a menu of their own.
  @MainActor
  func testTrialNoteOpensFromItsMenu() throws {
    let app = launch()
    app.buttons["library.add"].tap()
    let menu = app.buttons["library.menuTrial"]
    XCTAssertTrue(menu.waitForExistence(timeout: 30))
    XCTAssertEqual(menu.label, "More Samples")
    menu.tap()
    let title = "Türev: Teğetin Eğimi"
    let note = app.buttons[title].firstMatch
    XCTAssertTrue(note.waitForExistence(timeout: 30))
    let list = XCTAttachment(screenshot: app.screenshot())
    list.name = "trial-notes"
    list.lifetime = .keepAlways
    add(list)
    note.tap()
    XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 60), "the note")
    showLibrary(in: app)
    XCTAssertEqual(app.cells.staticTexts.matching(identifier: title).count, 1)
  }

  /// With notes in the library, Open Note comes first in the Add menu.
  @MainActor
  func testOpenNoteStaysInAddMenuWhenLibraryHasNotes() throws {
    let app = launch(importing: Self.longPage)
    XCTAssertTrue(app.webViews.staticTexts["Section 1"].waitForExistence(timeout: 30))
    showLibrary(in: app)
    app.buttons["library.add"].tap()
    let open = app.buttons["library.menuOpenNote"]
    XCTAssertTrue(open.waitForExistence(timeout: 30))
    XCTAssertTrue(open.isHittable)
    XCTAssertEqual(open.label, "Open Note")
  }

  /// Regression: reopening a note must show the same section the reader left, not just
  /// "somewhere below the top" (the earlier version of this test could not tell).
  @MainActor
  func testReopenedNoteReturnsToTheSectionLeft() throws {
    let app = launch(importing: Self.longPage)
    let web = app.webViews.firstMatch
    XCTAssertTrue(web.staticTexts["Section 1"].waitForExistence(timeout: 30))
    for _ in 0..<6 { web.swipeUp() }
    let left = try XCTUnwrap(visibleSection(in: web), "a section is on screen")
    XCTAssertNotEqual(left, "Section 1", "scrolled away from the top")

    leaveAndReopen(in: app)
    expectVisible(left, in: web)
  }

  /// Regression: opening the note and leaving before the place was restored must not
  /// overwrite the saved place with the top of the page (0).
  @MainActor
  func testOpeningAndLeavingAtOnceKeepsThePlace() throws {
    let app = launch(importing: Self.longPage, extra: ["-UITestSlowRestore"])
    let web = app.webViews.firstMatch
    XCTAssertTrue(web.staticTexts["Section 1"].waitForExistence(timeout: 30))
    for _ in 0..<6 { web.swipeUp() }
    let left = try XCTUnwrap(visibleSection(in: web))

    // Reopen and leave at once: the restore (delayed 3 s by the test flag) has not run.
    leaveAndReopen(in: app)
    XCTAssertTrue(web.staticTexts["Section 1"].waitForExistence(timeout: 30))
    leaveAndReopen(in: app)
    expectVisible(left, in: web, timeout: 15)
  }

  /// A look at the writing view and back does not lose the place on the page.
  @MainActor
  func testWritingAndBackKeepsThePlace() throws {
    let app = launch(importing: Self.longPage)
    let web = app.webViews.firstMatch
    XCTAssertTrue(web.staticTexts["Section 1"].waitForExistence(timeout: 30))
    for _ in 0..<6 { web.swipeUp() }
    let left = try XCTUnwrap(visibleSection(in: web), "a section is on screen")
    app.writeMode.tap()
    XCTAssertTrue(app.writeMode.waitUntilSelected(), "the writing screen opens")
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "write-where-you-read-\(left)"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    app.pageMode.tap()
    XCTAssertTrue(app.pageMode.waitUntilSelected())
    expectVisible(left, in: web)
  }

  /// The first "Section N" heading that is on screen.
  @MainActor
  private func visibleSection(in web: XCUIElement) -> String? {
    (1...40).map { "Section \($0)" }.first { title in
      let heading = web.staticTexts[title]
      return heading.exists && heading.isHittable
    }
  }

  @MainActor
  private func expectVisible(_ title: String, in web: XCUIElement, timeout: TimeInterval = 10) {
    let heading = web.staticTexts[title]
    XCTAssertTrue(heading.waitForExistence(timeout: 30))
    expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: heading)
    waitForExpectations(timeout: timeout)
    XCTAssertFalse(web.staticTexts["Section 1"].isHittable, "not back at the top")
  }

  /// iPhone: back to the library and open the note again. iPad (side by side): open
  /// another note, then this one, so the reader really closes in between.
  @MainActor
  private func leaveAndReopen(in app: XCUIApplication) {
    if UIDevice.current.userInterfaceIdiom == .pad {
      app.buttons["library.add"].tap()
      app.buttons["library.menuSample"].tap()
      XCTAssertTrue(app.navigationBars["The Water Cycle"].waitForExistence(timeout: 30))
    } else {
      showLibrary(in: app)
    }
    app.cells.staticTexts["Long Probe"].firstMatch.tap()
  }

  /// Share Note offers the system share sheet; PDF export stays a separate action.
  @MainActor
  func testShareNoteOpensShareSheetAndPDFStaysSeparate() throws {
    let app = launch(importing: Self.longPage)
    XCTAssertTrue(app.webViews.staticTexts["Section 1"].waitForExistence(timeout: 30))
    let share = app.buttons["reader.share"]
    XCTAssertEqual(share.label, "Share Note")
    share.tap()
    XCTAssertTrue(
      app.otherElements["ActivityListView"].waitForExistence(timeout: 10)
        || app.sheets.firstMatch.waitForExistence(timeout: 5),
      "system share sheet")
    if UIDevice.current.userInterfaceIdiom == .pad {
      // A popover there: a tap beside it closes it, a swipe does not.
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
    } else {
      app.swipeDown()
    }
    let more = app.buttons["reader.more"]
    expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: more)
    waitForExpectations(timeout: 30)
    more.tap()
    XCTAssertTrue(app.exportPDFButton.waitForExistence(timeout: 30))
  }

  /// iPhone: back to the library. iPad (regular width): the library is already beside
  /// the note, so there is nothing to do.
  @MainActor
  private func showLibrary(in app: XCUIApplication) {
    guard UIDevice.current.userInterfaceIdiom != .pad else { return }
    let back = app.navigationBars.buttons.element(boundBy: 0)
    if back.waitForExistence(timeout: 5) { back.tap() }
  }

  @MainActor
  private func launch(importing html: String? = nil, extra: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += ["-UITestInMemory", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    if let html {
      app.launchArguments += ["-UITestImportHTML", Data(html.utf8).base64EncodedString()]
    }
    app.launchArguments += extra
    app.launch()
    return app
  }
}
