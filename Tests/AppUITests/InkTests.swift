import XCTest

/// Phase 1P first delivery: write on the sample → close it → reopen → the ink is back
/// and can still be edited. Real Apple Pencil feel (palm, pressure, latency) is checked
/// on a device; here a simulated finger draws (`-UITestInMemory` allows finger drawing).
final class InkTests: XCTestCase {
  private static let otherNote = """
    <!DOCTYPE html><html><head><title>Other Note</title></head><body><p>Other</p></body></html>
    """

  @MainActor
  func testInkOnSampleSurvivesReopenAndStaysEditable() throws {
    let app = launch()
    openSample(in: app)

    // A finger draws here, so the hint says so (not "Apple Pencil"), until the first stroke.
    let document = startWriting(in: app)
    XCTAssertFalse(app.buttons["ink.undo"].isEnabled, "nothing to undo yet")
    let hint = app.staticTexts["ink.hint"]
    XCTAssertTrue(hint.waitForExistence(timeout: 30), "how to write and scroll")
    XCTAssertEqual(hint.label, "Write with your finger. Scroll with two fingers.")
    attachScreenshot(of: app, named: "ink-hint-finger")
    drawStroke(on: document)
    expectStrokes("1", in: app, "one stroke on page 1")
    XCTAssertTrue(hint.waitForNonExistence(timeout: 30), "gone after the first stroke")

    // Back to the interactive page: the live note (and its quiz) is shown again.
    app.pageMode.tap()
    XCTAssertTrue(app.pageMode.waitUntilSelected(), "the page is shown")
    XCTAssertTrue(app.webViews.firstMatch.isHittable)

    // Close the note (open another one), then open the sample again: the library marks
    // it, and it opens showing the writing, with Page one tap away.
    openNote(titled: "Other Note", in: app)
    XCTAssertTrue(app.pageMode.waitUntilSelected(), "not written on")
    showLibrary(in: app)
    XCTAssertTrue(
      handwritingMark(on: "The Water Cycle", in: app).waitForExistence(timeout: 30), "marked")
    XCTAssertFalse(handwritingMark(on: "Other Note", in: app).exists, "never written on")
    attachScreenshot(of: app, named: "library-handwriting-mark")
    openNote(titled: "The Water Cycle", in: app)
    let reopened = writingScreen(in: app)
    XCTAssertTrue(app.writeMode.waitUntilSelected(), "opens showing the writing")
    expectStrokes("1", in: app, "the stroke came back")

    // Still editable: a new stroke joins the old one; undo removes only the new one
    // (the reopened ink is loaded, not part of this session's undo history), redo
    // brings it back. No save failure is shown.
    drawStroke(on: reopened, offset: 0.2)
    expectStrokes("2", in: app)
    let undo = app.buttons["ink.undo"]
    let redo = app.buttons["ink.redo"]
    XCTAssertTrue(undo.waitUntilEnabled(), "the new stroke can be undone")
    XCTAssertFalse(redo.isEnabled, "nothing to redo yet")
    undo.tap()
    expectStrokes("1", in: app, "the earlier stroke stays")
    XCTAssertTrue(redo.waitUntilEnabled())
    redo.tap()
    expectStrokes("2", in: app)
    XCTAssertFalse(app.otherElements["ink.saveFailed"].exists)
  }

  /// Share with Handwriting: while writing, the share button sends the page with the
  /// ink as a PDF (system share sheet); the original file is shared from the
  /// interactive page.
  @MainActor
  func testShareWithHandwritingOpensShareSheet() throws {
    let app = launch()
    openSample(in: app)
    drawStroke(on: startWriting(in: app))
    expectStrokes("1", in: app)
    XCTAssertFalse(app.buttons["reader.share"].exists, "one share button while writing")

    // In the bar on iPad, first in the More menu on iPhone.
    let share = app.buttons["ink.shareMarked"]
    if !share.exists { app.buttons["reader.more"].firstMatch.tap() }
    XCTAssertTrue(share.waitForExistence(timeout: 10))
    share.tap()
    XCTAssertTrue(
      app.otherElements["ActivityListView"].waitForExistence(timeout: 10)
        || app.sheets.firstMatch.waitForExistence(timeout: 5),
      "system share sheet")
    XCTAssertFalse(app.alerts.firstMatch.exists, "no PDF error")
  }

  /// Writing close up: a pinch draws nothing, a stroke made while zoomed is kept, and both
  /// are there after the note is opened again. Whether the ink sits on the diagram and is
  /// sharp is measured by `InkZoomTests` and seen on the screenshots.
  @MainActor
  func testWritingWhileZoomedIsKept() throws {
    let app = launch()
    openSample(in: app)
    let document = startWriting(in: app)
    drawStroke(on: document)
    expectStrokes("1", in: app)
    attachScreenshot(of: app, named: "ink-fitted")

    document.pinch(withScale: 2.5, velocity: 2)
    expectStrokes("1", in: app, "a pinch draws nothing")
    attachScreenshot(of: app, named: "ink-zoomed")
    drawStroke(on: document, offset: 0.1)
    expectStrokes("2", in: app, "written close up")
    attachScreenshot(of: app, named: "ink-written-zoomed")
    // Pinching in starts at the edges of the view. On iPhone the lower finger lands on the
    // tool picker, so one finger is left on the page, and one finger writes.
    if UIDevice.current.userInterfaceIdiom == .pad {
      document.pinch(withScale: 0.2, velocity: -2)
      expectStrokes("2", in: app, "pinching in draws nothing")
      attachScreenshot(of: app, named: "ink-fitted-again")
    }

    openNote(titled: "Other Note", in: app)
    openNote(titled: "The Water Cycle", in: app)
    _ = writingScreen(in: app)
    expectStrokes("2", in: app, "kept")
    attachScreenshot(of: app, named: "ink-reopened")
  }

  /// iPad: rotating keeps the same page with its ink (the working copy has a fixed
  /// layout). Exact alignment over the diagram is checked by eye on the screenshots.
  @MainActor
  func testInkSurvivesRotationOnIPad() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
    let app = launch()
    openSample(in: app)
    drawStroke(on: startWriting(in: app))
    expectStrokes("1", in: app)
    attachScreenshot(of: app, named: "ink-portrait")

    XCUIDevice.shared.orientation = .landscapeLeft
    expectStrokes("1", in: app)
    attachScreenshot(of: app, named: "ink-landscape")
    XCUIDevice.shared.orientation = .portrait
    expectStrokes("1", in: app)
  }

  /// Phase 1P recovery on iPad: page 1 has a recovered drawing (three strokes, seeded
  /// with `-UITestSeedRecoveredInk` the way a conflict leaves one). Recover Writing ›
  /// Page 1 brings it back, it can be written on, and it is still there after the note
  /// is closed and opened again. The real conflict between two writers is covered by
  /// Core's `InkRecoveryTests`; real Apple Pencil on a device is a separate check.
  @MainActor
  func testRecoverDrawingOnIPadRestoresAndStaysEditable() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
    let app = launch(extra: ["-UITestSeedRecoveredInk"])
    openSample(in: app)
    let document = startWriting(in: app)
    expectStrokes("0", in: app, "page 1 starts empty")

    let recover = app.buttons["ink.recover"]
    XCTAssertTrue(recover.waitForExistence(timeout: 30), "Recover Writing is offered")
    recover.tap()
    let pageOne = app.buttons["ink.recover.0"]
    XCTAssertTrue(pageOne.waitForExistence(timeout: 30), "page 1 is listed")
    attachScreenshot(of: app, named: "recover-menu")
    pageOne.tap()
    expectStrokes("3", in: app, "the recovered drawing is back")
    XCTAssertFalse(app.alerts.firstMatch.exists, "no error")
    XCTAssertFalse(app.otherElements["ink.saveFailed"].exists, "saved")

    drawStroke(on: document, offset: 0.2)
    expectStrokes("4", in: app, "editable after recovering")

    openNote(titled: "Other Note", in: app)
    openNote(titled: "The Water Cycle", in: app)
    _ = writingScreen(in: app)
    expectStrokes("4", in: app, "kept after closing and reopening the note")
  }

  /// No room on the disk: the stroke stays on the page, the reader is told, and Try Again
  /// saves it once there is room.
  @MainActor
  func testWritingOnAFullDiskIsReportedAndSavedLater() throws {
    let app = launch(extra: ["-UITestFullDisk"])
    openSample(in: app)
    drawStroke(on: startWriting(in: app))
    let retry = app.buttons["ink.retry"]
    XCTAssertTrue(retry.waitForExistence(timeout: 30), "said that it is not saved")
    expectStrokes("1", in: app, "still on the page")
    attachScreenshot(of: app, named: "ink-not-saved")
    try AccessibilityAudit.run(on: app, inside: app.otherElements["ink.saveFailed"])

    sleep(8)  // Room again; nothing is tried until the reader asks.
    XCTAssertTrue(retry.exists, "never reported as saved by itself")
    retry.tap()
    XCTAssertTrue(retry.waitForNonExistence(timeout: 30), "saved")
    expectStrokes("1", in: app)
  }

  /// Two windows wrote on the same page. Whichever writing is kept, the other one is there
  /// to be recovered (its menu is in the bar on iPad).
  @MainActor
  func testKeepMineAfterAnotherWindowWrote() throws {
    try chooseAfterAnotherWindowWrote("ink.keepMine", kept: "1", recovered: "3")
  }

  @MainActor
  func testUseOtherAfterAnotherWindowWrote() throws {
    try chooseAfterAnotherWindowWrote("ink.useOther", kept: "3", recovered: "1")
  }

  @MainActor
  private func chooseAfterAnotherWindowWrote(
    _ choice: String, kept: String, recovered: String
  ) throws {
    let app = launch(extra: ["-UITestOtherWindow"])
    openSample(in: app)
    drawStroke(on: startWriting(in: app))
    let button = app.buttons[choice]
    XCTAssertTrue(button.waitForExistence(timeout: 30), "asked which writing to keep")
    expectStrokes("1", in: app, "nothing changes before the choice")
    attachScreenshot(of: app, named: "\(choice)-question")
    try AccessibilityAudit.run(on: app, inside: app.otherElements["ink.conflict"])

    button.tap()
    XCTAssertTrue(button.waitForNonExistence(timeout: 30), "answered")
    expectStrokes(kept, in: app, "the chosen writing")
    XCTAssertFalse(app.buttons["ink.retry"].exists, "saved")
    guard UIDevice.current.userInterfaceIdiom == .pad else { return }
    let recover = app.buttons["ink.recover"]
    XCTAssertTrue(recover.waitForExistence(timeout: 30), "the other one was not thrown away")
    recover.tap()
    let pageOne = app.buttons["ink.recover.0"]
    XCTAssertTrue(pageOne.waitForExistence(timeout: 30))
    pageOne.tap()
    expectStrokes(recovered, in: app, "the other writing")
  }

  // MARK: - Helpers

  @MainActor
  private func handwritingMark(on title: String, in app: XCUIApplication) -> XCUIElement {
    app.cells.containing(.staticText, identifier: title).firstMatch
      .descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "Has handwriting")).firstMatch
  }

  @MainActor
  private func openSample(in app: XCUIApplication) {
    showLibrary(in: app)
    app.buttons["library.add"].tap()
    app.buttons["library.menuSample"].tap()
    XCTAssertTrue(app.webViews.staticTexts["The Water Cycle"].waitForExistence(timeout: 30))
  }

  @MainActor
  private func openNote(titled title: String, in app: XCUIApplication) {
    showLibrary(in: app)
    app.cells.staticTexts[title].firstMatch.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 30))
  }

  /// Switches to Write and returns the working copy's PDF view. PDFKit does not expose the
  /// per-page canvases to accessibility, so tests draw on the PDF view and read the
  /// stroke count from the test-only `ink.strokes` element. If the writing screen does
  /// not open, the screenshot and any alert text say why.
  @MainActor
  private func startWriting(in app: XCUIApplication) -> XCUIElement {
    XCTAssertTrue(app.writeMode.waitForExistence(timeout: 30))
    app.writeMode.tap()
    return writingScreen(in: app)
  }

  /// The writing screen, opened by the switch or by opening a note that has writing.
  @MainActor
  private func writingScreen(in app: XCUIApplication) -> XCUIElement {
    let document = app.descendants(matching: .any)["ink.document"]
    if !document.waitForExistence(timeout: 15) {
      attachScreenshot(of: app, named: "writing-did-not-open")
      let alerts = app.alerts.allElementsBoundByIndex.map(\.label).joined(separator: " | ")
      XCTFail("the writing screen did not open; alerts: [\(alerts)]")
    }
    return document
  }

  /// Strokes on page 1, as the ink session holds them.
  @MainActor
  private func expectStrokes(
    _ count: String, in app: XCUIApplication, _ message: String = "",
    file: StaticString = #filePath, line: UInt = #line
  ) {
    let probe = app.descendants(matching: .any)["ink.strokes"]
    XCTAssertTrue(probe.waitForExistence(timeout: 30), "ink.strokes", file: file, line: line)
    let matches = NSPredicate(format: "value == %@", count)
    let result = XCTWaiter.wait(
      for: [XCTNSPredicateExpectation(predicate: matches, object: probe)], timeout: 30)
    XCTAssertEqual(
      result, .completed, "strokes: \(probe.value ?? "-") \(message)", file: file, line: line)
  }

  /// A short stroke across the upper part of page 1 (where the diagram is); `offset`
  /// moves it down (fraction of the view height).
  @MainActor
  private func drawStroke(on document: XCUIElement, offset: CGFloat = 0) {
    let start = document.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25 + offset))
    let end = document.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3 + offset))
    start.press(forDuration: 0.05, thenDragTo: end)
  }

  /// iPhone: back to the library. iPad (regular width): it is already beside the note.
  @MainActor
  private func showLibrary(in app: XCUIApplication) {
    guard UIDevice.current.userInterfaceIdiom != .pad, !app.buttons["library.add"].exists
    else { return }
    let back = app.navigationBars.buttons.element(boundBy: 0)
    if back.waitForExistence(timeout: 5) { back.tap() }
  }

  @MainActor
  private func attachScreenshot(of app: XCUIApplication, named name: String) {
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = name
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  @MainActor
  private func launch(extra: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += ["-UITestInMemory", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launchArguments += extra
    app.launchArguments += ["-UITestImportHTML", Data(Self.otherNote.utf8).base64EncodedString()]
    app.launch()
    XCTAssertTrue(app.webViews.staticTexts["Other"].waitForExistence(timeout: 30))
    return app
  }
}
