import PencilKit
import UIKit

/// One page's canvas. The drawing always is in page points, on the canvas and on disk; the
/// canvas's zoom scale brings it to the size of the page on screen. So a stroke lands on
/// the same spot at any size, a pen is as thick on an iPhone as on an iPad, and nothing is
/// recalculated when the page is zoomed or turned.
final class InkPageOverlay: UIView {
  /// Ink is drawn anew up to this many screen points per page point. Closer than that it
  /// is enlarged: a whole page at such a size would take too much memory.
  static let sharpestScale: CGFloat = 4
  /// For a poster that is less: its canvas gets no larger than this many square points.
  static let largestCanvas: CGFloat = 16_000_000

  static func sharpestScale(for pageSize: CGSize) -> CGFloat {
    let area = pageSize.width * pageSize.height
    return area > 0 ? min(sharpestScale, (largestCanvas / area).squareRoot()) : sharpestScale
  }

  let pageIndex: Int
  let canvas = InkCanvasView()
  /// The overlay was put on screen.
  var onMoveToWindow: (() -> Void)?
  private let pageSize: CGSize
  /// The drawing as stored.
  private(set) var stored = PKDrawing()
  /// What `show` put on the canvas. A delegate callback for exactly this drawing
  /// (sync or later) is not a user change, so it is never saved or sent back to
  /// another window (no ping-pong between two windows on the same note).
  private var shownDrawing = PKDrawing()

  init(pageIndex: Int, pageSize: CGSize) {
    self.pageIndex = pageIndex
    self.pageSize = pageSize
    super.init(frame: CGRect(origin: .zero, size: pageSize))
    backgroundColor = .clear
    canvas.backgroundColor = .clear
    canvas.isOpaque = false
    // Ink is drawn on white paper in Dark Mode too (same as `MarkedPDF`).
    canvas.overrideUserInterfaceStyle = .light
    // The PDF view scrolls and zooms; the canvas only draws.
    canvas.isScrollEnabled = false
    canvas.pinchGestureRecognizer?.isEnabled = false
    canvas.contentInsetAdjustmentBehavior = .never
    addSubview(canvas)
    matchScreen()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    guard window != nil else { return }
    matchScreen()
    onMoveToWindow?()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    matchScreen()
    reportStrokes()
  }

  /// Draws the ink at the size the page has on screen now. PDFKit may make the overlay
  /// larger or enlarge it as a picture; only the second needs the canvas's own transform.
  /// Never under a pen that is down: that could cut the stroke. It is done when it lifts.
  func matchScreen() {
    guard pageSize.width > 0, bounds.width > 0, !isWriting else { return }
    let laidOut = bounds.width / pageSize.width
    let onScreen = window == nil ? laidOut : convert(bounds, to: nil).width / pageSize.width
    guard onScreen > 0 else { return }
    let sharp = min(onScreen, Self.sharpestScale(for: pageSize))
    let size = CGSize(width: pageSize.width * sharp, height: pageSize.height * sharp)
    let fit = CGAffineTransform(scaleX: laidOut / sharp, y: laidOut / sharp)
    let center = CGPoint(x: bounds.midX, y: bounds.midY)
    if abs(canvas.zoomScale - sharp) > 0.001 || canvas.bounds.size != size {
      canvas.transform = .identity
      canvas.bounds = CGRect(origin: .zero, size: size)
      canvas.minimumZoomScale = sharp
      canvas.maximumZoomScale = sharp
      canvas.zoomScale = sharp
      canvas.contentSize = size
      canvas.contentOffset = .zero
    }
    canvas.transform = fit
    canvas.center = center
  }

  private var isWriting: Bool {
    let state = canvas.drawingGestureRecognizer.state
    return state == .began || state == .changed
  }

  /// Shows stored data, e.g. when opening or from another window.
  func show(storedDrawing data: Data) {
    guard let drawing = try? PKDrawing(data: data) else {
      // Not shown, so not writable either: a new stroke would replace what is stored.
      canvas.isUserInteractionEnabled = false
      return
    }
    canvas.isUserInteractionEnabled = true
    show(drawing)
  }

  func show(_ drawing: PKDrawing) {
    stored = drawing
    shownDrawing = drawing
    canvas.drawing = drawing
  }

  /// After the user drew or erased: the new drawing, or nil if the change came from
  /// `show` (nothing to save).
  func storedDrawingIfUserChanged() -> Data? {
    guard canvas.drawing != shownDrawing else { return nil }
    stored = canvas.drawing
    shownDrawing = stored
    reportStrokes()
    return stored.dataRepresentation()
  }

  /// Lets UI tests check that ink came back after reopening (not shown to users).
  private func reportStrokes() {
    if UITestSupport.isInMemory { canvas.accessibilityValue = String(stored.strokes.count) }
  }
}
