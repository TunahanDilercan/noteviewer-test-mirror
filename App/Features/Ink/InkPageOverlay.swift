import PencilKit
import UIKit

/// One page's canvas. Keeps the drawing in page points and shows it scaled to the
/// overlay's current width, so the same strokes land on the same spot at any size.
final class InkPageOverlay: UIView {
  let pageIndex: Int
  let canvas = InkCanvasView()
  /// The overlay was put on screen.
  var onMoveToWindow: (() -> Void)?
  private let pageSize: CGSize
  /// The drawing in page points (what is stored).
  private(set) var stored = PKDrawing()
  private var appliedWidth: CGFloat = 0
  /// What `apply()` put on the canvas. A delegate callback for exactly this drawing
  /// (sync or later) is not a user change, so it is never saved or sent back to
  /// another window (no ping-pong between two windows on the same note).
  private var appliedDrawing = PKDrawing()

  init(pageIndex: Int, pageSize: CGSize) {
    self.pageIndex = pageIndex
    self.pageSize = pageSize
    super.init(frame: CGRect(origin: .zero, size: pageSize))
    backgroundColor = .clear
    canvas.backgroundColor = .clear
    canvas.isOpaque = false
    // Ink is drawn on white paper in Dark Mode too (same as `MarkedPDF`).
    canvas.overrideUserInterfaceStyle = .light
    // The PDF view scrolls; the canvas only draws.
    canvas.isScrollEnabled = false
    canvas.frame = bounds
    canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(canvas)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil { onMoveToWindow?() }
  }

  private var scale: CGFloat {
    pageSize.width > 0 && bounds.width > 0 ? bounds.width / pageSize.width : 1
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    canvas.contentSize = bounds.size
    if bounds.width != appliedWidth { apply() }
    if UITestSupport.isInMemory {
      // Lets UI tests check that ink came back after reopening (not shown to users).
      canvas.accessibilityValue = String(stored.strokes.count)
    }
  }

  /// Shows stored data (page points), e.g. when opening or from another window.
  func show(storedDrawing data: Data) {
    guard let drawing = try? PKDrawing(data: data) else {
      // Not shown, so not writable either: a new stroke would replace what is stored.
      canvas.isUserInteractionEnabled = false
      return
    }
    canvas.isUserInteractionEnabled = true
    show(drawing)
  }

  /// Shows a drawing in page points.
  func show(_ drawing: PKDrawing) {
    stored = drawing
    apply()
  }

  /// After the user drew or erased: the new drawing in page points, or nil if the
  /// change came from `show` (nothing to save).
  func storedDrawingIfUserChanged() -> Data? {
    guard canvas.drawing != appliedDrawing else { return nil }
    let inverse = 1 / scale
    stored = canvas.drawing.transformed(using: CGAffineTransform(scaleX: inverse, y: inverse))
    appliedDrawing = canvas.drawing
    if UITestSupport.isInMemory { canvas.accessibilityValue = String(stored.strokes.count) }
    return stored.dataRepresentation()
  }

  private func apply() {
    appliedWidth = bounds.width
    appliedDrawing = stored.transformed(using: CGAffineTransform(scaleX: scale, y: scale))
    canvas.drawing = appliedDrawing
  }
}
