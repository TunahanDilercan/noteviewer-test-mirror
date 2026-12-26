import XCTest

/// Runs Apple's accessibility audit and fails with a readable list of the offending
/// elements (the default failure message does not say which element failed).
enum AccessibilityAudit {
  @MainActor
  /// - Parameter overSheet: the screen under test is a sheet; on iPad the dimmed content
  ///   behind it stays visible but is (correctly) hidden from accessibility while the
  ///   sheet is modal. Only that case — visible text with no element — is accepted.
  /// - Parameter part: reports only what lies inside this element, for our own notice over
  ///   a page and tools that are not ours.
  static func run(
    on app: XCUIApplication, overSheet: Bool = false, inside part: XCUIElement? = nil,
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    var problems = try Self.problems(on: app, for: .all, overSheet: overSheet, inside: part)
    // The full audit changes the text size and measures while things move: it reported text
    // that had grown (run 51645305583), black on light gray in the middle of a scrolled page
    // as poor contrast (run 51819134302), and a whole sheet it had passed half a minute
    // before (run 51826076590). Both are measured again, each on its own, on a screen that
    // had time to come to rest. What is really wrong is reported every time.
    for type in [XCUIAccessibilityAuditType.dynamicType, .contrast] {
      for pause in [0.0, 2, 4] where problems.contains(where: { $0.type == type }) {
        if pause > 0 { Thread.sleep(forTimeInterval: pause) }
        let again = try Self.problems(on: app, for: type, overSheet: overSheet, inside: part)
        problems.removeAll { problem in
          problem.type == type && !again.contains { $0.message == problem.message }
        }
      }
    }
    if !problems.isEmpty {
      let screenshot = XCTAttachment(screenshot: app.screenshot())
      screenshot.name = "accessibility-audit"
      screenshot.lifetime = .keepAlways
      XCTContext.runActivity(named: "Accessibility audit failure") { activity in
        activity.add(screenshot)
      }
      XCTFail(
        "Accessibility audit:\n" + problems.map(\.message).joined(separator: "\n"),
        file: file, line: line)
    }
  }

  private struct Problem {
    let type: XCUIAccessibilityAuditType
    let message: String
  }

  @MainActor
  private static func problems(
    on app: XCUIApplication, for types: XCUIAccessibilityAuditType, overSheet: Bool,
    inside part: XCUIElement?
  ) throws -> [Problem] {
    var problems: [Problem] = []
    let visible = visibleArea(in: app)
    let area = part?.frame
    try app.performAccessibilityAudit(for: types) { issue in
      if isAccepted(issue) { return true }
      if let area {
        guard let element = issue.element, area.contains(element.frame) else { return true }
      }
      if issue.auditType == .contrast, let element = issue.element,
        !visible.contains(element.frame)
      {
        // Partly off screen, under a bar or beyond its scroll view: the audit measures
        // pixels it cannot see. Fully visible text is always checked.
        return true
      }
      if overSheet, issue.element == nil,
        issue.compactDescription.localizedCaseInsensitiveContains("inaccessible text")
      {
        return true
      }
      let element = issue.element
      let identity = [element?.identifier, element?.label]
        .compactMap { $0 }
        .filter { !$0.isEmpty }
        .joined(separator: " / ")
      let type = element.map { String(describing: $0.elementType) } ?? "?"
      let message =
        "\(issue.compactDescription) — \(type) [\(identity)] — \(issue.detailedDescription)"
      problems.append(Problem(type: issue.auditType, message: message))
      return true
    }
    return problems
  }

  /// Where content is fully drawn: the window, below the navigation bars, inside the
  /// frontmost scroll view, and above the bottom edge effect.
  @MainActor
  private static func visibleArea(in app: XCUIApplication) -> CGRect {
    var area = app.windows.firstMatch.frame
    // Behind a sheet nothing can be tapped. The last one alone is not enough: on iOS 27 it
    // can be the library behind the sheet of an iPad.
    let scrolls = app.scrollViews.allElementsBoundByIndex
    if let scroll = (scrolls.last { $0.isHittable } ?? scrolls.last)?.frame, !scroll.isEmpty {
      area = area.intersection(scroll)
    }
    let barsBottom = app.navigationBars.allElementsBoundByIndex
      .map(\.frame)
      .filter { $0.intersects(area) }
      .map(\.maxY)
      .max()
    if let barsBottom, barsBottom > area.minY {
      area = CGRect(
        x: area.minX, y: barsBottom, width: area.width, height: area.maxY - barsBottom)
    }
    area.size.height -= bottomEdge
    return area
  }

  /// The iOS 26 scroll edge effect fades content near the bottom edge.
  private static let bottomEdge: CGFloat = 44

  /// The system secondary label color (ContentUnavailableView description, captions)
  /// is reported as "Contrast nearly passed". We accept Apple's own semantic colors;
  /// every other contrast failure and every other audit type still fails.
  @MainActor
  private static func isAccepted(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
    if issue.auditType == .contrast
      && issue.compactDescription.localizedCaseInsensitiveContains("nearly passed")
    {
      return true
    }
    // The shadow of the glass toolbar falls behind this text, and the audit takes the
    // shadow for the background. On iOS 27 it also reported black license text on a white
    // sheet (run 51942033815), and black text on the light gray sidebar of an iPad, 17:1 in
    // its own picture (run 52003877688). They are measured here instead.
    if issue.auditType == .contrast, let element = issue.element,
      ["reader.onlineNotice", "library.emptySidebar"].contains(element.identifier)
        || element.identifier.hasPrefix("licenses."),
      element.isHittable,
      let contrast = PixelContrast.lowest(in: element.screenshot().image)
    {
      return contrast >= 4.5
    }
    // An email address and library names such as "Chart.js": VoiceOver reads them, and no
    // wording could replace them. Only those elements.
    if issue.auditType == .sufficientElementDescription,
      ["support.address", "licenses.name"].contains(issue.element?.identifier)
    {
      return true
    }
    // Text inside a note is the note's own; the app shows it as it came.
    if issue.auditType == .hitRegion,
      issue.detailedDescription.contains("WebAccessibilityObjectWrapper")
    {
      return true
    }
    // The system's search field shortens its prompt at large sizes; it cannot wrap.
    if issue.auditType == .textClipped,
      issue.detailedDescription.contains("UISearchBarTextField")
    {
      return true
    }
    // UIKit navigation-bar titles (UILabel) truncate by design at large sizes and offer
    // the Large Content Viewer; our own SwiftUI text is never accepted here.
    return issue.auditType == .textClipped
      && issue.detailedDescription.contains("UILabel")
  }
}
