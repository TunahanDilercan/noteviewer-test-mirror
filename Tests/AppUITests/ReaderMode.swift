import XCTest

/// The reader's Page | Write switch. A segmented control shows its segments to tests as
/// buttons in order; their labels are translated, so they are found by position.
extension XCUIApplication {
  @MainActor var pageMode: XCUIElement { modeSegment(0) }
  @MainActor var writeMode: XCUIElement { modeSegment(1) }

  @MainActor
  private func modeSegment(_ index: Int) -> XCUIElement {
    segmentedControls["reader.mode"].buttons.element(boundBy: index)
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
