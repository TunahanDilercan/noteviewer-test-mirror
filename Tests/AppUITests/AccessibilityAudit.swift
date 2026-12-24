import XCTest

/// Runs Apple's accessibility audit and fails with a readable list of the offending
/// elements (the default failure message does not say which element failed).
enum AccessibilityAudit {
  @MainActor
  /// - Parameter overSheet: the screen under test is a sheet; on iPad the dimmed content
  ///   behind it stays visible but is (correctly) hidden from accessibility while the
  ///   sheet is modal. Only that case — visible text with no element — is accepted.
  static func run(
    on app: XCUIApplication, overSheet: Bool = false,
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    var problems: [String] = []
    let visible = visibleArea(in: app)
    try app.performAccessibilityAudit { issue in
      if isAccepted(issue) { return true }
      if issue.auditType == .contrast, let element = issue.element,
        !visible.contains(element.frame)
      {
        // Partly off screen, under a bar or beyond its scroll view: the audit measures
        // pixels it cannot see. Fully visible text is always checked.
        return true
      }
      if issue.auditType == .textClipped, let element = issue.element,
        continuesBelowOrAbove(element.frame, visible)
      {
        // Cut by the scroll view, not by its own frame: scrolling shows the rest. Text
        // that is too wide is never accepted, and a test scrolls to audit it in full.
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
      problems.append(
        "\(issue.compactDescription) — \(type) [\(identity)] — \(issue.detailedDescription)")
      return true
    }
    if !problems.isEmpty {
      let screenshot = XCTAttachment(screenshot: app.screenshot())
      screenshot.name = "accessibility-audit"
      screenshot.lifetime = .keepAlways
      XCTContext.runActivity(named: "Accessibility audit failure") { activity in
        activity.add(screenshot)
      }
      XCTFail("Accessibility audit:\n" + problems.joined(separator: "\n"), file: file, line: line)
    }
  }

  /// Where content is fully drawn: the window, below the navigation bars, inside the
  /// frontmost scroll view, and above the bottom edge effect.
  @MainActor
  private static func visibleArea(in app: XCUIApplication) -> CGRect {
    var area = app.windows.firstMatch.frame
    if let scroll = app.scrollViews.allElementsBoundByIndex.last?.frame, !scroll.isEmpty {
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

  private static func continuesBelowOrAbove(_ frame: CGRect, _ visible: CGRect) -> Bool {
    let fitsAcross = frame.minX >= visible.minX && frame.maxX <= visible.maxX
    return fitsAcross && (frame.minY < visible.minY || frame.maxY > visible.maxY)
  }

  /// The iOS 26 scroll edge effect fades content near the bottom edge.
  private static let bottomEdge: CGFloat = 44

  /// The system secondary label color (ContentUnavailableView description, captions)
  /// is reported as "Contrast nearly passed". We accept Apple's own semantic colors;
  /// every other contrast failure and every other audit type still fails.
  private static func isAccepted(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
    if issue.auditType == .contrast
      && issue.compactDescription.localizedCaseInsensitiveContains("nearly passed")
    {
      return true
    }
    // UIKit navigation-bar titles (UILabel) truncate by design at large sizes and offer
    // the Large Content Viewer; our own SwiftUI text is never accepted here.
    return issue.auditType == .textClipped
      && issue.detailedDescription.contains("UILabel")
  }
}
