import XCTest

/// The reader's Page | Write switch. The labels are translated, so the segments are found by
/// their place on the screen: in a right-to-left language Page is on the right. The order of
/// the buttons does not say it, iOS 26 lists them from left to right and iOS 27 as they are read.
extension XCUIApplication {
  @MainActor var pageMode: XCUIElement { modeSegment(0) }
  @MainActor var writeMode: XCUIElement { modeSegment(1) }

  @MainActor
  private func modeSegment(_ index: Int) -> XCUIElement {
    let isMirrored = ["(ar)", "(fa)", "(he)", "(ur)"].contains(where: launchArguments.contains)
    let segments = segmentedControls["reader.mode"].buttons
    _ = segments.element(boundBy: 1).waitForExistence(timeout: 30)
    let first = segments.element(boundBy: 0).frame.minX
    let isFirstLeft = first < segments.element(boundBy: 1).frame.minX
    return segments.element(boundBy: isFirstLeft == isMirrored ? 1 - index : index)
  }
}

extension XCUIElement {
  @MainActor
  func waitUntilEnabled(timeout: TimeInterval = 30) -> Bool {
    let enabled = NSPredicate(format: "exists == true AND isEnabled == true")
    let expectation = XCTNSPredicateExpectation(predicate: enabled, object: self)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
  }

  @MainActor
  func waitUntilSelected(timeout: TimeInterval = 30) -> Bool {
    let selected = NSPredicate(format: "exists == true AND isSelected == true")
    let expectation = XCTNSPredicateExpectation(predicate: selected, object: self)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
  }
}
