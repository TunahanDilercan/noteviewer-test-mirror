import XCTest

/// Takes the pictures the store pages are made from, in the languages named
/// (`TEST_RUNNER_STORE_LANGUAGES="en tr de"`). An ordinary run skips it.
final class StorePictureTests: ScreenTourCase {
  /// Title and folder of the notes in the library. Other languages show the English ones.
  private static let libraries: [String: [(title: String, folder: String)]] = [
    "en": [
      ("The Heart and Blood Flow", "Biology"), ("Derivatives: the Slope of a Curve", "Math"),
      ("Logic Gates", "Computing"), ("The First 36 Elements", "Chemistry"),
      ("Supply and Demand", "Economics"),
    ],
    "tr": [
      ("Kalp ve Kan Dolaşımı", "Biyoloji"), ("Türev: Teğetin Eğimi", "Matematik"),
      ("Mantık Kapıları", "Bilişim"), ("İlk 36 Element", "Kimya"), ("Arz ve Talep", "Ekonomi"),
    ],
    "de": [
      ("Herz und Blutkreislauf", "Biologie"), ("Ableitung: Steigung einer Kurve", "Mathe"),
      ("Logikgatter", "Informatik"), ("Die ersten 36 Elemente", "Chemie"),
      ("Angebot und Nachfrage", "Wirtschaft"),
    ],
  ]

  @MainActor
  func testPicturesInNamedLanguages() throws {
    let named = ProcessInfo.processInfo.environment["STORE_LANGUAGES"] ?? ""
    let languages = named.split(separator: " ").map(String.init)
    try XCTSkipIf(languages.isEmpty, "no languages named")
    for language in languages {
      XCTContext.runActivity(named: language) { _ in
        writing(in: language)
        answer(in: language)
        darkPage(in: language)
      }
    }
  }

  /// The note written on, the library with its handwriting mark, then the share sheet with
  /// the PDF.
  @MainActor
  private func writing(in language: String) {
    let app = openSample(in: language, extra: ["-UITestHandwriting"])
    let title = app.webViews.staticTexts.firstMatch.label
    toggleSidebar(in: app)
    app.writeMode.tap()
    let strokes = app.descendants(matching: .any)["ink.strokes"].firstMatch
    XCTAssertTrue(strokes.waitForExistence(timeout: 60))
    XCTAssertTrue(
      Poll.until(timeout: 30) { (strokes.value as? String) != "0" }, "the handwriting is there")
    pause()
    picture(of: app, "store-\(language)-2-write")

    if UIDevice.current.userInterfaceIdiom == .pad {
      toggleSidebar(in: app)
      pause()
      picture(of: app, "store-\(language)-3-library")
      toggleSidebar(in: app)
    } else {
      app.navigationBars.buttons.element(boundBy: 0).tap()
      XCTAssertTrue(app.buttons["library.add"].waitForExistence(timeout: 30))
      pause()
      picture(of: app, "store-\(language)-3-library")
      // By its title: the first cell is the "Today" heading.
      app.cells.staticTexts[title].firstMatch.tap()
      XCTAssertTrue(app.writeMode.waitUntilSelected(), "opens showing the writing")
    }

    let share = app.buttons["ink.shareMarked"]
    if !share.exists { app.buttons["reader.more"].firstMatch.tap() }
    XCTAssertTrue(share.waitForExistence(timeout: 10))
    share.tap()
    XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 30))
    pause()
    picture(of: app, "store-\(language)-4-share")
  }

  /// The first question of the quiz answered right (its first answer is the right one).
  @MainActor
  private func answer(in language: String) {
    let app = openSample(in: language)
    toggleSidebar(in: app)
    let page = app.webViews.firstMatch
    let answer = page.buttons.element(boundBy: 0)
    XCTAssertTrue(answer.waitForExistence(timeout: 30))
    // The question in the middle of the screen, away from the bars.
    for _ in 0..<8 where answer.frame.midY > app.frame.height * 0.55 {
      let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
      start.press(
        forDuration: 0.05,
        thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)),
        withVelocity: .slow, thenHoldForDuration: 0.3)
    }
    answer.tap()
    let feedback = page.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '✓'"))
    XCTAssertTrue(feedback.firstMatch.waitForExistence(timeout: 15), "the answer is right")
    pause()
    picture(of: app, "store-\(language)-1-answer")
  }

  @MainActor
  private func darkPage(in language: String) {
    let app = openSample(in: language, extra: ["-UITestDark"])
    pause()
    picture(of: app, "store-\(language)-5-dark")
  }

  @MainActor
  private func openSample(in language: String, extra: [String] = []) -> XCUIApplication {
    let notes = Self.libraries[language] ?? Self.libraries["en"] ?? []
    let lines = notes.map { "\($0.title)|\($0.folder)" }.joined(separator: "\n")
    let app = launch(
      ["-UITestSeedNotes", Data(lines.utf8).base64EncodedString()] + extra, language: language,
      locale: language)
    let add = app.buttons["library.add"]
    XCTAssertTrue(add.waitForExistence(timeout: 60))
    XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 30))
    add.tap()
    let sample = app.buttons["library.menuSample"]
    XCTAssertTrue(sample.waitForExistence(timeout: 30))
    sample.tap()
    XCTAssertTrue(app.webViews.staticTexts.firstMatch.waitForExistence(timeout: 60))
    return app
  }

  /// iPad: without the library beside it the note gets the whole width.
  @MainActor
  private func toggleSidebar(in app: XCUIApplication) {
    guard UIDevice.current.userInterfaceIdiom == .pad else { return }
    let toggle = app.buttons["ToggleSidebar"].firstMatch
    if toggle.waitForExistence(timeout: 5) {
      toggle.tap()
    } else {
      // The system names this button; the picture is still useful without the tap.
      add(XCTAttachment(string: app.navigationBars.debugDescription))
    }
  }

  /// Animations end and previews load before the picture.
  @MainActor
  private func pause() { _ = Poll.until(timeout: 3) { false } }
}
