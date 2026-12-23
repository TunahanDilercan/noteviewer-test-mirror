import DesignSystem
import PencilKit
import SwiftUI
import UIKit

/// What writes on a page right now. The other gesture scrolls: with Apple Pencil one
/// finger scrolls, while a writing finger leaves scrolling to two fingers.
enum InkInput: Equatable {
  case finger
  case pencil

  /// PencilKit's rule for the canvas's `.default` drawing policy: with the tool picker on
  /// screen the user's "Only Draw with Apple Pencil" setting decides, otherwise only
  /// Apple Pencil draws. `anyInput` is the `.anyInput` policy (UI tests).
  static func current(anyInput: Bool, isToolPickerVisible: Bool, pencilOnly: Bool) -> InkInput {
    anyInput || (isToolPickerVisible && !pencilOnly) ? .finger : .pencil
  }

  var hint: LocalizedStringResource {
    switch self {
    case .finger: .Reader.inkHintFinger
    case .pencil: .Reader.inkHint
    }
  }
}

/// A page's canvas. Its hint is asked for when it is read, because the drawing setting
/// can change while the page is on screen (tool picker, Settings).
final class InkCanvasView: PKCanvasView {
  var currentHint: (() -> String)?

  /// The note's history instead of the window's (`InkUndoManager`).
  var history: UndoManager?
  override var undoManager: UndoManager? { history }

  /// The canvas has the focus for the tool picker, not for typing: without this the
  /// keyboard came up when a menu opened over the page.
  private let noKeyboard = UIView()
  override var inputView: UIView? { noKeyboard }

  override var accessibilityHint: String? {
    get { currentHint?() ?? super.accessibilityHint }
    set { super.accessibilityHint = newValue }
  }
}

/// Says how to write and how to scroll, on a note nothing was written on yet. Touches
/// pass through it, and it does not move the page.
struct InkHintLabel: View {
  let controller: InkController
  @State private var input: InkInput?
  @State private var toolPickerHeight: CGFloat = 0
  /// The tool picker's own height when it floats or is shrunk to a circle.
  @ScaledMetric private var floatingPicker: CGFloat = 128

  var body: some View {
    // Not a Group: an empty Group has no view for `.task` to run on.
    ZStack {
      if let input {
        Text(input.hint)
          .font(.footnote)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, Spacing.m)
          .padding(.vertical, Spacing.xs)
          .background(.regularMaterial, in: .rect(cornerRadius: Radius.box))
          .accessibilityIdentifier("ink.hint")
      }
    }
    .padding(Spacing.s)
    // Above the tools, so it covers neither the page's title nor the first stroke.
    .padding(.bottom, max(toolPickerHeight, floatingPicker))
    .allowsHitTesting(false)
    .task {
      // There is no notification for the drawing setting, so it is read again while the
      // hint is up. The first read waits until the tool picker is on screen.
      while (try? await Task.sleep(for: .seconds(1))) != nil {
        input = controller.input
        toolPickerHeight = controller.toolPickerHeight
      }
    }
  }
}
