import XCTest

/// Takes the pictures the store pages are made from, in the languages named
/// (`TEST_RUNNER_STORE_LANGUAGES="en tr de"`). An ordinary run skips it.
final class StorePictureTests: ScreenTourCase {
  @MainActor
  func testPicturesInNamedLanguages() throws {
    let named = ProcessInfo.processInfo.environment["STORE_LANGUAGES"] ?? ""
    let languages = named.split(separator: " ").map(String.init)
    try XCTSkipIf(languages.isEmpty, "no languages named")
    for language in languages {
      try XCTContext.runActivity(named: language) { _ in
        try answer(in: language)
        try write(in: language)
        try library(in: language)
        try darkPage(in: language)
      }
    }
  }

  /// The quiz on the cut heart: its first question asks for the left ventricle.
  @MainActor
  private func answer(in language: String) throws {
    let app = try openHeart(in: language, extra: ["-UITestHideSidebar"])
    let page = app.webViews.firstMatch
    startQuiz(on: page)
    let heart = page.images.firstMatch
    XCTAssertTrue(heart.waitForExistence(timeout: 15))
    heart.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.5)).tap()
    pause()
    picture(of: app, "store-\(language)-1-answer")
  }

  /// The stage's own buttons can be on or off, which makes them switches: the first plain
  /// button starts the quiz, and the quiz opens the cut heart.
  @MainActor
  private func startQuiz(on page: XCUIElement) {
    let start = page.buttons.firstMatch
    XCTAssertTrue(start.waitForExistence(timeout: 15))
    start.tap()
    pause()
  }

  /// The cut heart written on, then the share sheet with the PDF.
  @MainActor
  private func write(in language: String) throws {
    let app = try openHeart(
      in: language, extra: ["-UITestHideSidebar", "-UITestHandwriting", "-UITestHeart"])
    startQuiz(on: app.webViews.firstMatch)
    app.writeMode.tap()
    let strokes = app.descendants(matching: .any)["ink.strokes"].firstMatch
    XCTAssertTrue(strokes.waitForExistence(timeout: 60))
    XCTAssertTrue(
      Poll.until(timeout: 30) { (strokes.value as? String) != "0" }, "the handwriting is there")
    // On a slow machine PencilKit draws it seconds after the canvas has it.
    XCTAssertTrue(Poll.until(timeout: 60) { showsYellowInk(app) }, "the handwriting is drawn")
    pause()
    picture(of: app, "store-\(language)-2-write")

    let share = app.buttons["ink.shareMarked"]
    if !share.exists { app.buttons["reader.more"].firstMatch.tap() }
    XCTAssertTrue(share.waitForExistence(timeout: 10))
    share.tap()
    let sheet = app.otherElements["ActivityListView"]
    guard sheet.waitForExistence(timeout: 90) else {
      return XCTFail("no share sheet, so no picture of it")
    }
    // The small picture and "PDF Document · 1.1 MB" come a moment after the file's name.
    let isReady = NSPredicate(format: "label CONTAINS 'PDF' AND NOT label CONTAINS '.pdf'")
    _ = sheet.descendants(matching: .any).matching(isReady).firstMatch
      .waitForExistence(timeout: 15)
    pause()
    picture(of: app, "store-\(language)-4-share")
  }

  /// iPhone: the list of notes. iPad: the list beside the open heart.
  @MainActor
  private func library(in language: String) throws {
    let app = try openHeart(in: language)
    if UIDevice.current.userInterfaceIdiom != .pad {
      app.navigationBars.buttons.element(boundBy: 0).tap()
      XCTAssertTrue(app.buttons["library.add"].waitForExistence(timeout: 30))
    }
    pause()
    picture(of: app, "store-\(language)-3-library")
  }

  /// The way of the blood, in the dark.
  @MainActor
  private func darkPage(in language: String) throws {
    let app = try openHeart(in: language, extra: ["-UITestHideSidebar", "-UITestDark"])
    let switches = app.webViews.firstMatch.switches
    XCTAssertGreaterThanOrEqual(switches.count, 2, "cut open, names on a wide screen, blood flow")
    switches.element(boundBy: switches.count - 1).tap()
    pause()
    picture(of: app, "store-\(language)-5-dark")
  }

  /// The heart note in this language, handed over like "Open in". `pictures.yml` builds the
  /// notes with `samples/heart/build_all.py` and names their folder.
  @MainActor
  private func openHeart(in language: String, extra: [String] = []) throws -> XCUIApplication {
    let path = try "\(folder())/\(language).html"
    XCTAssertTrue(FileManager.default.fileExists(atPath: path), "no heart note: \(path)")
    let app = try launch(
      [
        "-UITestSeedNotes", seeds(for: language), "-UITestOpenPath", path,
        "-UITestOpenName", text("title", in: language),
      ] + extra,
      language: language, locale: language)
    XCTAssertTrue(app.webViews.buttons.firstMatch.waitForExistence(timeout: 150))
    pause()
    return app
  }

  /// The other notes in the library, written beside the heart notes.
  private func seeds(for language: String) throws -> String {
    try Data(text("library", in: language).utf8).base64EncodedString()
  }

  private func text(_ kind: String, in language: String) throws -> String {
    try String(contentsOfFile: "\(folder())/\(language).\(kind).txt", encoding: .utf8)
  }

  private func folder() throws -> String {
    try XCTUnwrap(
      ProcessInfo.processInfo.environment["HEART_NOTES"], "no folder of heart notes named")
  }

  /// The ring around the ventricle. Only the upper part of the screen counts: one of the
  /// pens in the tool picker is yellow too.
  @MainActor
  private func showsYellowInk(_ app: XCUIApplication) -> Bool {
    guard let image = app.screenshot().image.cgImage else { return false }
    let (width, height) = (image.width, image.height)
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let isDrawn = pixels.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard isDrawn else { return false }
    let yellow = stride(from: 0, to: width * (height * 6 / 10) * 4, by: 4).count { start in
      pixels[start] > 230 && pixels[start + 1] > 180 && pixels[start + 2] < 110
    }
    return yellow > 300
  }

  /// Animations end and previews load before the picture.
  @MainActor
  private func pause() { _ = Poll.until(timeout: 3) { false } }
}
