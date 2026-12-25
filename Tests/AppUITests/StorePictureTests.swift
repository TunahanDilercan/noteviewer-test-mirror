import XCTest

/// Takes the pictures the store pages are made from, in the languages named
/// (`TEST_RUNNER_STORE_LANGUAGES="en tr de"`). An ordinary run skips it.
final class StorePictureTests: ScreenTourCase {
  /// Title and folder of the notes in the library. Other languages show the English ones.
  private static let libraries: [String: [(title: String, folder: String)]] = [
    "en": [
      ("Photosynthesis", "Biology"), ("Derivatives: the Slope of a Curve", "Math"),
      ("Logic Gates", "Computing"), ("The First 36 Elements", "Chemistry"),
      ("Supply and Demand", "Economics"),
    ],
    "tr": [
      ("Fotosentez", "Biyoloji"), ("Türev: Teğetin Eğimi", "Matematik"),
      ("Mantık Kapıları", "Bilişim"), ("İlk 36 Element", "Kimya"), ("Arz ve Talep", "Ekonomi"),
    ],
    "de": [
      ("Fotosynthese", "Biologie"), ("Ableitung: Steigung einer Kurve", "Mathe"),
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
      try XCTContext.runActivity(named: language) { _ in
        try answer(in: language)
        try write(in: language)
        try library(in: language)
        darkPage(in: language)
      }
    }
  }

  /// The quiz on the cut heart: its first question asks for the left ventricle.
  @MainActor
  private func answer(in language: String) throws {
    let app = try openHeart(in: language, extra: ["-UITestHideSidebar"])
    let page = app.webViews.firstMatch
    // The stage's buttons come first: cut, names (iPad only) and blood flow; then the quiz.
    let isPad = UIDevice.current.userInterfaceIdiom == .pad
    page.buttons.element(boundBy: isPad ? 3 : 2).tap()
    pause()
    let heart = page.images.firstMatch
    XCTAssertTrue(heart.waitForExistence(timeout: 15))
    heart.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.5)).tap()
    pause()
    picture(of: app, "store-\(language)-1-answer")
  }

  /// The cut heart written on, then the share sheet with the PDF.
  @MainActor
  private func write(in language: String) throws {
    let app = try openHeart(
      in: language, extra: ["-UITestHideSidebar", "-UITestHandwriting", "-UITestHeart"])
    app.webViews.firstMatch.buttons.element(boundBy: 0).tap()
    pause()
    app.writeMode.tap()
    let strokes = app.descendants(matching: .any)["ink.strokes"].firstMatch
    XCTAssertTrue(strokes.waitForExistence(timeout: 60))
    XCTAssertTrue(
      Poll.until(timeout: 30) { (strokes.value as? String) != "0" }, "the handwriting is there")
    pause()
    picture(of: app, "store-\(language)-2-write")

    let share = app.buttons["ink.shareMarked"]
    if !share.exists { app.buttons["reader.more"].firstMatch.tap() }
    XCTAssertTrue(share.waitForExistence(timeout: 10))
    share.tap()
    XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 30))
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

  /// The sample note in the dark.
  @MainActor
  private func darkPage(in language: String) {
    let app = launch(
      ["-UITestSeedNotes", seeds(for: language), "-UITestDark"], language: language,
      locale: language)
    let add = app.buttons["library.add"]
    XCTAssertTrue(add.waitForExistence(timeout: 60))
    XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 30))
    add.tap()
    let sample = app.buttons["library.menuSample"]
    XCTAssertTrue(sample.waitForExistence(timeout: 30))
    sample.tap()
    XCTAssertTrue(app.webViews.staticTexts.firstMatch.waitForExistence(timeout: 60))
    pause()
    picture(of: app, "store-\(language)-5-dark")
  }

  /// The heart note in this language, handed over like "Open in". `pictures.yml` builds the
  /// notes with `samples/heart/build_all.py` and names their folder.
  @MainActor
  private func openHeart(in language: String, extra: [String] = []) throws -> XCUIApplication {
    let folder = try XCTUnwrap(
      ProcessInfo.processInfo.environment["HEART_NOTES"], "no folder of heart notes named")
    let path = "\(folder)/\(language).html"
    XCTAssertTrue(FileManager.default.fileExists(atPath: path), "no heart note: \(path)")
    let app = launch(
      ["-UITestSeedNotes", seeds(for: language), "-UITestOpenPath", path] + extra,
      language: language, locale: language)
    XCTAssertTrue(app.webViews.buttons.firstMatch.waitForExistence(timeout: 60))
    pause()
    return app
  }

  private func seeds(for language: String) -> String {
    let notes = Self.libraries[language] ?? Self.libraries["en"] ?? []
    let lines = notes.map { "\($0.title)|\($0.folder)" }.joined(separator: "\n")
    return Data(lines.utf8).base64EncodedString()
  }

  /// Animations end and previews load before the picture.
  @MainActor
  private func pause() { _ = Poll.until(timeout: 3) { false } }
}
