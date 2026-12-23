/// What can be undone and redone while writing on a note.
///
/// Each step holds a page's whole drawing before and after, in page points. So a step
/// stays right when its page scrolls away and comes back, or when the pages change size.
public struct EditHistory<Drawing: Equatable> {
  private struct Step {
    let page: Int
    let before: Drawing
    var after: Drawing
  }

  /// The tool is down on a page.
  private struct Gesture {
    let page: Int
    /// What it changes now belongs to the last step.
    var hasStep = false
  }

  private let limit: Int
  private var done: [Step] = []
  private var undone: [Step] = []
  private var gesture: Gesture?

  public init(limit: Int = 100) {
    self.limit = max(limit, 1)
  }

  public var canUndo: Bool { !done.isEmpty }
  public var canRedo: Bool { !undone.isEmpty }

  /// The pen or eraser touched a page. All it changes until `endGesture` is one step:
  /// one pass of the eraser can report every stroke it removes.
  public mutating func beginGesture(page: Int) { gesture = Gesture(page: page) }
  public mutating func endGesture() { gesture = nil }

  /// The user changed a page.
  public mutating func record(page: Int, before: Drawing, after: Drawing) {
    guard before != after else { return }
    undone.removeAll()
    let isInGesture = gesture?.page == page
    if isInGesture, gesture?.hasStep == true, done.last?.page == page {
      done[done.count - 1].after = after
      return
    }
    done.append(Step(page: page, before: before, after: after))
    if done.count > limit { done.removeFirst() }
    if isInGesture { gesture?.hasStep = true }
  }

  /// - Returns: the page to change and what to show on it.
  public mutating func undo() -> (page: Int, drawing: Drawing)? {
    guard let step = done.popLast() else { return nil }
    gesture = nil
    undone.append(step)
    return (step.page, step.before)
  }

  public mutating func redo() -> (page: Int, drawing: Drawing)? {
    guard let step = undone.popLast() else { return nil }
    gesture = nil
    done.append(step)
    return (step.page, step.after)
  }

  /// The page was changed by something else (another window, a recovered drawing): going
  /// back to an older drawing of it would throw that away.
  public mutating func forget(page: Int) {
    done.removeAll { $0.page == page }
    undone.removeAll { $0.page == page }
    if gesture?.page == page { gesture = nil }
  }
}
