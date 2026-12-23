import Testing

@testable import Core

@Suite("Undo while writing")
struct EditHistoryTests {
  @Test("Undo and redo walk through the steps of all pages, newest first")
  func walksThroughSteps() {
    var history = EditHistory<String>()
    #expect(!history.canUndo && !history.canRedo)
    history.record(page: 0, before: "", after: "a")
    history.record(page: 2, before: "", after: "x")
    history.record(page: 0, before: "a", after: "ab")

    expect(history.undo(), 0, "a")
    expect(history.undo(), 2, "")
    #expect(history.canUndo && history.canRedo)
    expect(history.redo(), 2, "x")
    expect(history.redo(), 0, "ab")
    #expect(history.redo() == nil)
    #expect(history.canUndo)
  }

  @Test("Writing after an undo drops what was undone")
  func newWritingDropsRedo() {
    var history = EditHistory<String>()
    history.record(page: 0, before: "", after: "a")
    _ = history.undo()
    history.record(page: 0, before: "", after: "b")
    #expect(!history.canRedo)
    expect(history.undo(), 0, "")
    #expect(!history.canUndo)
  }

  @Test("One pass of the eraser is one step, the next one is another")
  func gestureIsOneStep() {
    var history = EditHistory<String>()
    history.beginGesture(page: 0)
    history.record(page: 0, before: "abc", after: "ab")
    history.record(page: 0, before: "ab", after: "a")
    history.endGesture()
    history.beginGesture(page: 0)
    history.record(page: 0, before: "a", after: "")
    history.endGesture()

    expect(history.undo(), 0, "a")
    expect(history.undo(), 0, "abc")
    #expect(!history.canUndo)
    expect(history.redo(), 0, "a")
  }

  @Test("Changes without a tool on the page (cut, paste) are steps of their own")
  func changesOutsideGestures() {
    var history = EditHistory<String>()
    history.beginGesture(page: 0)
    history.record(page: 0, before: "", after: "a")
    history.endGesture()
    history.record(page: 0, before: "a", after: "aa")
    history.record(page: 0, before: "aa", after: "aaa")
    expect(history.undo(), 0, "aa")
    expect(history.undo(), 0, "a")
  }

  @Test("Undo in the middle of a gesture starts a new step")
  func undoDuringGesture() {
    var history = EditHistory<String>()
    history.record(page: 0, before: "", after: "a")
    history.beginGesture(page: 0)
    history.record(page: 0, before: "a", after: "ab")
    expect(history.undo(), 0, "a")
    history.record(page: 0, before: "a", after: "ac")
    expect(history.undo(), 0, "a")
    expect(history.undo(), 0, "")
  }

  @Test("A page changed elsewhere is left alone; the other pages can still be undone")
  func forgetsAPage() {
    var history = EditHistory<String>()
    history.record(page: 0, before: "", after: "a")
    history.record(page: 1, before: "", after: "x")
    history.record(page: 1, before: "x", after: "xy")
    _ = history.undo()
    history.forget(page: 1)
    #expect(!history.canRedo)
    expect(history.undo(), 0, "")
    #expect(!history.canUndo)
  }

  @Test("Another window writing on another page does not split a pass of the eraser")
  func otherPageDuringGesture() {
    var history = EditHistory<String>()
    history.beginGesture(page: 0)
    history.record(page: 0, before: "abc", after: "ab")
    history.forget(page: 6)
    history.record(page: 0, before: "ab", after: "a")
    expect(history.undo(), 0, "abc")
    #expect(!history.canUndo)
  }

  @Test("No change is no step, and only the newest steps are kept")
  func limits() {
    var history = EditHistory<Int>(limit: 3)
    history.record(page: 0, before: 7, after: 7)
    #expect(!history.canUndo)
    for value in 0..<5 { history.record(page: 0, before: value, after: value + 1) }
    var last: Int?
    while let step = history.undo() { last = step.drawing }
    #expect(last == 2)
  }

  private func expect<Value: Equatable>(
    _ step: (page: Int, drawing: Value)?, _ page: Int, _ drawing: Value,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    #expect(step?.page == page, sourceLocation: sourceLocation)
    #expect(step?.drawing == drawing, sourceLocation: sourceLocation)
  }
}
