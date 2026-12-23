import Core
import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// Lets the ink screen reach the PDF view (undo, pages, drawing input) without owning it.
@MainActor
final class InkController {
  fileprivate weak var pdfView: PDFView?
  fileprivate weak var coordinator: InkDocumentView.Coordinator?

  /// What writes on the pages right now; nil when no pages are on screen.
  var input: InkInput? { coordinator?.input }

  /// How much of the pages' lower edge the tool picker covers (0 when it floats).
  var toolPickerHeight: CGFloat { coordinator?.toolPickerHeight(in: pdfView) ?? 0 }

  /// The page (0-based) the working copy opens on; nil: the one written on last.
  var openingPage: Int?

  /// The pages on screen; nil when the writing view is not.
  var shownPages: (current: Int?, visible: Set<Int>, count: Int)? {
    guard let pdfView, let document = pdfView.document else { return nil }
    return (
      pdfView.currentPage.map(document.index(for:)),
      Set(pdfView.visiblePages.map(document.index(for:))), document.pageCount
    )
  }

  var canUndo: Bool { pdfView?.undoManager?.canUndo ?? false }
  var canRedo: Bool { pdfView?.undoManager?.canRedo ?? false }

  func undo() { pdfView?.undoManager?.undo() }
  func redo() { pdfView?.undoManager?.redo() }

  /// Puts the tools away. Called before the pages leave the screen.
  func stop() { coordinator?.stop() }

  /// Scrolls to a page (0-based), e.g. after its drawing was recovered.
  func show(page index: Int) {
    guard let pdfView, let page = pdfView.document?.existingPage(at: index) else { return }
    pdfView.go(to: page)
  }

  /// The working copy already open on screen (no second read from disk).
  var document: PDFDocument? { pdfView?.document }
}

/// Opens on a given page. `go(to:)` has no effect before the view has a size, so the
/// page is shown at the first layout, once: later layouts (rotation) keep the user's place.
final class InkPDFView: PDFView {
  var initialPage: Int?

  /// Only the canvases take the focus (`InkCanvasView`).
  override var canBecomeFirstResponder: Bool { false }

  private var hasEnteredWindow = false

  /// The undo history belongs to the window: what is left there is from pages that are
  /// gone, and undoing it would change nothing the user can see.
  override func didMoveToWindow() {
    super.didMoveToWindow()
    guard window != nil, !hasEnteredWindow else { return }
    hasEnteredWindow = true
    undoManager?.removeAllActions()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let index = initialPage, bounds.width > 0, bounds.height > 0 else { return }
    initialPage = nil
    if index > 0, let page = document?.existingPage(at: index) { go(to: page) }
  }
}

extension PDFDocument {
  /// `page(at:)` raises an exception for an index outside the document.
  fileprivate func existingPage(at index: Int) -> PDFPage? {
    (0..<pageCount).contains(index) ? page(at: index) : nil
  }
}

/// The working copy (a fixed-layout PDF) with one PencilKit canvas over each page.
///
/// PDFKit moves, zooms and re-scales each page overlay together with its page, so
/// rotating, zooming or narrowing the window keeps ink on the same diagram. Drawings
/// are stored in page points (independent of the on-screen scale) and scaled to the
/// overlay when shown. What draws and what scrolls: see `InkInput`.
struct InkDocumentView: UIViewRepresentable {
  let documentURL: URL
  let session: InkSession
  let controller: InkController
  /// UI tests on the simulator draw with a (simulated) finger.
  let allowsFingerDrawing: Bool
  let pageLabel: @MainActor (_ page: Int, _ count: Int) -> String
  let hint: @MainActor (InkInput) -> String

  func makeCoordinator() -> Coordinator {
    Coordinator(
      session: session, allowsFingerDrawing: allowsFingerDrawing, pageLabel: pageLabel,
      hint: hint)
  }

  func makeUIView(context: Context) -> PDFView {
    let view = InkPDFView()
    view.displayMode = .singlePageContinuous
    view.displayDirection = .vertical
    view.autoScales = true
    view.backgroundColor = .secondarySystemBackground
    view.pageOverlayViewProvider = context.coordinator
    // Overlays receive touches only in markup mode.
    view.isInMarkupMode = true
    view.document = PDFDocument(url: documentURL)
    view.initialPage = controller.openingPage ?? session.lastWrittenPage
    view.accessibilityIdentifier = "ink.document"
    controller.pdfView = view
    controller.coordinator = context.coordinator
    context.coordinator.start()
    return view
  }

  func updateUIView(_ view: PDFView, context: Context) {
    controller.pdfView = view
    controller.coordinator = context.coordinator
  }

  static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) {
    coordinator.stop()
  }

  @MainActor
  final class Coordinator: NSObject, PKCanvasViewDelegate {
    private let session: InkSession
    private let allowsFingerDrawing: Bool
    private let pageLabel: @MainActor (Int, Int) -> String
    private let hint: @MainActor (InkInput) -> String
    private let origin = UUID()
    private let toolPicker = PKToolPicker()
    private var overlays: [Int: InkPageOverlay] = [:]
    /// Writing ended: no page may bring the tool picker back.
    private var isStopped = false

    init(
      session: InkSession, allowsFingerDrawing: Bool,
      pageLabel: @escaping @MainActor (Int, Int) -> String,
      hint: @escaping @MainActor (InkInput) -> String
    ) {
      self.session = session
      self.allowsFingerDrawing = allowsFingerDrawing
      self.pageLabel = pageLabel
      self.hint = hint
      super.init()
      // The page is always white paper, also in Dark Mode: without this PencilKit would
      // show black ink as white on it. Colors in the picker match what is drawn.
      toolPicker.colorUserInterfaceStyle = .light
    }

    /// What writes on the pages right now (the tool picker's own switch changes it).
    var input: InkInput {
      .current(
        anyInput: allowsFingerDrawing, isToolPickerVisible: toolPicker.isVisible,
        pencilOnly: UIPencilInteraction.prefersPencilOnlyDrawing)
    }

    /// Another window drew on the same note: show it here too.
    func start() {
      session.addListener(origin) { [weak self] page, drawing in
        self?.overlays[page]?.show(storedDrawing: drawing)
      }
    }

    /// Writing ended (called again when the view goes away). The picker floats over the
    /// whole window and outlives its canvases: without hiding it here it stayed on
    /// screen over the live page, the library and the next note.
    func stop() {
      isStopped = true
      session.removeListener(origin)
      for overlay in overlays.values { release(overlay) }
    }

    func toolPickerHeight(in view: UIView?) -> CGFloat {
      guard let view else { return 0 }
      let covered = toolPicker.frameObscured(in: view)
      return covered.isNull ? 0 : max(0, view.bounds.maxY - covered.minY)
    }

    /// Whether the tool picker is on screen.
    var isToolPickerVisible: Bool { toolPicker.isVisible }

    private func release(_ overlay: InkPageOverlay) {
      toolPicker.setVisible(false, forFirstResponder: overlay.canvas)
      toolPicker.removeObserver(overlay.canvas)
      overlay.canvas.resignFirstResponder()
    }

    fileprivate func overlay(index: Int, pageCount: Int, pageSize: CGSize) -> UIView? {
      if let existing = overlays[index] { return existing }

      let overlay = InkPageOverlay(pageIndex: index, pageSize: pageSize)
      let canvas = overlay.canvas
      canvas.delegate = self
      canvas.drawingPolicy = allowsFingerDrawing ? .anyInput : .default
      canvas.accessibilityLabel = pageLabel(index + 1, pageCount)
      canvas.currentHint = { [weak self] in self.map { $0.hint($0.input) } ?? "" }
      canvas.accessibilityIdentifier = "ink.page.\(index)"
      if let stored = session.drawing(page: index) { overlay.show(storedDrawing: stored) }

      toolPicker.addObserver(canvas)
      if !isStopped { toolPicker.setVisible(true, forFirstResponder: canvas) }
      // After PDFKit finished putting the page on screen.
      overlay.onMoveToWindow = { [weak self] in Task { self?.keepToolPicker() } }
      overlays[index] = overlay
      return overlay
    }

    /// The tool picker is visible while one of the canvases is first responder. Pages
    /// come and go while scrolling (and the note may open on a later page), so another
    /// visible page takes over when that canvas is gone.
    private func keepToolPicker() {
      guard !isStopped, !overlays.values.contains(where: { $0.canvas.isFirstResponder })
      else { return }
      overlays.values.first { $0.window != nil }?.canvas.becomeFirstResponder()
    }

    fileprivate func overlayWillDisappear(_ view: UIView) {
      guard let overlay = view as? InkPageOverlay else { return }
      // Nothing is lost: every finished stroke was already handed to the session.
      overlays[overlay.pageIndex] = nil
      // First to another visible page, so the picker does not blink while scrolling.
      keepToolPicker()
      release(overlay)
    }

    // MARK: PKCanvasViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
      guard let overlay = canvasView.superview as? InkPageOverlay,
        let drawing = overlay.storedDrawingIfUserChanged()
      else { return }
      session.update(page: overlay.pageIndex, drawing: drawing, from: origin)
    }
  }
}

// PDFKit calls these on the main thread, but the protocol is not main-actor isolated.
// `PDFPage` is not Sendable, so only plain values (index, count, size) cross into the
// main actor; the page object itself never does.
extension InkDocumentView.Coordinator: PDFPageOverlayViewProvider {
  nonisolated func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
    guard let document = page.document else { return nil }
    let index = document.index(for: page)
    let pageCount = document.pageCount
    let pageSize = page.bounds(for: .mediaBox).size
    return MainActor.assumeIsolated {
      overlay(index: index, pageCount: pageCount, pageSize: pageSize)
    }
  }

  nonisolated func pdfView(
    _ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage
  ) {
    MainActor.assumeIsolated { overlayWillDisappear(overlayView) }
  }
}

/// One page's canvas. Keeps the drawing in page points and shows it scaled to the
/// overlay's current width, so the same strokes land on the same spot at any size.
final class InkPageOverlay: UIView {
  let pageIndex: Int
  let canvas = InkCanvasView()
  /// The overlay was put on screen.
  var onMoveToWindow: (() -> Void)?
  private let pageSize: CGSize
  /// The drawing in page points (what is stored).
  private var stored = PKDrawing()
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
