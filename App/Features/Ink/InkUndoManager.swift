import Foundation

/// Answers the system's undo requests (the tool picker's buttons, three-finger swipe,
/// shake) with the note's own history (`EditHistory`).
///
/// PencilKit's own undo steps belong to one canvas. A page's canvas is replaced when the
/// page scrolls away, so those steps would change a drawing nobody sees any more, and
/// could save it over what was written since. They are not taken.
final class InkUndoManager: UndoManager {
  var canUndoStep: () -> Bool = { false }
  var canRedoStep: () -> Bool = { false }
  var undoStep: () -> Void = {}
  var redoStep: () -> Void = {}

  override init() {
    super.init()
    disableUndoRegistration()
  }

  override var canUndo: Bool { canUndoStep() }
  override var canRedo: Bool { canRedoStep() }
  override func undo() { undoStep() }
  override func redo() { redoStep() }
}
