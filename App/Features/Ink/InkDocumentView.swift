import Core
import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// Lets the ink screen reach the PDF view (undo, pages, drawing input) without owning it.
@MainActor
@Observable
final class InkController {
  @ObservationIgnored fileprivate weak var pdfView: PDFView?
  @ObservationIgnored fileprivate weak var coordinator: InkDocumentView.Coordinator?

  /// Whether there is something to undo or redo; the buttons follow these.
  fileprivate(set) var canUndo = false
  fileprivate(set) var canRedo = false

  /// What writes on the pages right now; nil when no pages are on screen.
  var input: InkInput? { coordinator?.input }

  /// How much of the pages' lower edge the tool picker covers (0 when it floats).
  var toolPickerHeight: CGFloat { coordinator?.toolPickerHeight(in: pdfView) ?? 0 }

  /// The page (0-based) the working copy opens on; nil: the one written on last.
  @ObservationIgnored var openingPage: Int?

  /// The pages on screen; nil when the writing view is not.
  var shownPages: (current: Int?, visible: Set<Int>, count: Int)? {
    guard let pdfView, let document = pdfView.document else { return nil }
    return (
      pdfView.currentPage.map(document.index(for:)),
      Set(pdfView.visiblePages.map(document.index(for:))), document.pageCount
    )
  }

  func undo() { coordinator?.undo() }
  func redo() { coordinator?.redo() }

  /// A sheet or a question is over the pages. The tools float above everything in the window,
  /// so they make way and come back with the page.
  @ObservationIgnored var isCovered = false {
    didSet { coordinator?.isCovered = isCovered }
  }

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
///
/// The page can be zoomed from the width of the view up to `closestZoom` times that, and a
/// poster also out until all of it shows and in until its small print can be written on.
/// When the view gets another width, a page that filled it fills it again, and a zoomed
/// one stays as close as it was.
final class InkPDFView: PDFView {
  static let closestZoom: CGFloat = 5
  /// Every page can be brought at least this close (screen points per page point).
  static let closestScale: CGFloat = 2
  /// Paper is narrower than this, posters are wider (`PosterPage.narrowest`).
  static let widestPaper: CGFloat = 900

  var initialPage: Int?
  private var fittedWidth: CGFloat = 0
  private var fittedScale: CGFloat = 1

  /// Only the canvases take the focus (`InkCanvasView`).
  override var canBecomeFirstResponder: Bool { false }

  override func layoutSubviews() {
    super.layoutSubviews()
    fitZoomToWidth()
    guard let index = initialPage, bounds.width > 0, bounds.height > 0 else { return }
    initialPage = nil
    if index > 0, let page = document?.existingPage(at: index) { go(to: page) }
  }

  private func fitZoomToWidth() {
    guard bounds.width > 0, bounds.width != fittedWidth, document != nil else { return }
    let fit = scaleFactorForSizeToFit
    guard fit > 0 else { return }
    // Until the user zooms, the view itself follows its width.
    let zoom = autoScales || fittedWidth == 0 ? 1 : scaleFactor / fittedScale
    fittedWidth = bounds.width
    fittedScale = fit
    maxScaleFactor = max(fit * Self.closestZoom, Self.closestScale)
    minScaleFactor = min(fit, wholePosterScale ?? fit)
    if abs(zoom - 1) > 0.01 {
      scaleFactor = min(max(fit * zoom, minScaleFactor), maxScaleFactor)
    } else {
      scaleFactor = fit
      autoScales = true
    }
  }

  /// Shows a poster from its top to its bottom edge; nil for paper.
  private var wholePosterScale: CGFloat? {
    guard let document, document.pageCount == 1,
      let size = document.existingPage(at: 0)?.bounds(for: .mediaBox).size,
      size.width > Self.widestPaper, size.height > 0
    else { return nil }
    return bounds.height * 0.97 / size.height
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
/// PDFKit moves and zooms each page overlay together with its page, so rotating, zooming
/// or narrowing the window keeps ink on the same diagram; `InkPageOverlay` draws the ink
/// anew at the size that results. What draws and what scrolls: see `InkInput`.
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
    context.coordinator.controller = controller
    context.coordinator.isCovered = controller.isCovered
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
    weak var controller: InkController?
    /// The user's changes, over all pages.
    private var history = EditHistory<PKDrawing>()
    private let undoManager = InkUndoManager()
    /// Writing ended: no page may bring the tool picker back.
    private var isStopped = false
    /// Something is shown over the pages (`InkController.isCovered`).
    var isCovered = false {
      didSet {
        guard isCovered != oldValue, !isStopped else { return }
        for overlay in overlays.values {
          toolPicker.setVisible(!isCovered, forFirstResponder: overlay.canvas)
        }
        // What was on top may have taken the focus.
        if !isCovered { keepToolPicker() }
      }
    }
    private var zoomObserver: (any NSObjectProtocol)?
    private var zoomEnd: Task<Void, Never>?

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
      // The pen, its colour and width are the same in the next note and after a relaunch.
      // UI tests always start with the pen, whatever the test before them did.
      if UITestSupport.isInMemory {
        let pen = toolPicker.toolItems.first {
          ($0 as? PKToolPickerInkingItem)?.inkingTool.inkType == .pen
        }
        if let pen { toolPicker.selectedToolItem = pen }
      } else {
        toolPicker.stateAutosaveName = "ink"
      }
      undoManager.canUndoStep = { [weak self] in self?.history.canUndo ?? false }
      undoManager.canRedoStep = { [weak self] in self?.history.canRedo ?? false }
      undoManager.undoStep = { [weak self] in self?.undo() }
      undoManager.redoStep = { [weak self] in self?.redo() }
    }

    /// What writes on the pages right now (the tool picker's own switch changes it).
    var input: InkInput {
      .current(
        anyInput: allowsFingerDrawing, isToolPickerVisible: toolPicker.isVisible,
        pencilOnly: UIPencilInteraction.prefersPencilOnlyDrawing)
    }

    /// Another window drew on the same note, or a drawing was recovered: show it here too.
    func start() {
      session.addListener(origin) { [weak self] page, drawing in
        self?.overlays[page]?.show(storedDrawing: drawing)
        self?.history.forget(page: page)
        self?.historyDidChange()
      }
      historyDidChange()
      zoomObserver = NotificationCenter.default.addObserver(
        forName: .PDFViewScaleChanged, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.zoomChanged() }
      }
    }

    /// Comes many times during a pinch. The ink is drawn anew once it has ended.
    private func zoomChanged() {
      zoomEnd?.cancel()
      zoomEnd = Task { [weak self] in
        guard (try? await Task.sleep(for: .milliseconds(120))) != nil, let self else { return }
        for overlay in overlays.values { overlay.matchScreen() }
      }
    }

    func undo() { show(history.undo()) }
    func redo() { show(history.redo()) }

    /// The page may have scrolled away since: then it is brought back, so the user sees
    /// what changed.
    private func show(_ step: (page: Int, drawing: PKDrawing)?) {
      guard let (page, drawing) = step else { return }
      overlays[page]?.show(drawing)
      session.update(page: page, drawing: drawing.dataRepresentation(), from: origin)
      if controller?.shownPages?.visible.contains(page) == false { controller?.show(page: page) }
      historyDidChange()
    }

    private func historyDidChange() {
      controller?.canUndo = history.canUndo
      controller?.canRedo = history.canRedo
      // The tool picker's own undo buttons listen to this.
      NotificationCenter.default.post(name: .NSUndoManagerDidCloseUndoGroup, object: undoManager)
    }

    /// Writing ended (called again when the view goes away). The picker floats over the
    /// whole window and outlives its canvases: without hiding it here it stayed on
    /// screen over the live page, the library and the next note.
    func stop() {
      isStopped = true
      session.removeListener(origin)
      zoomEnd?.cancel()
      if let zoomObserver { NotificationCenter.default.removeObserver(zoomObserver) }
      zoomObserver = nil
      for overlay in overlays.values { release(overlay) }
    }

    func toolPickerHeight(in view: UIView?) -> CGFloat {
      guard let view else { return 0 }
      let covered = toolPicker.frameObscured(in: view)
      return covered.isNull ? 0 : max(0, view.bounds.maxY - covered.minY)
    }

    /// The page's canvas, while the page is on screen.
    func shownOverlay(page: Int) -> InkPageOverlay? { overlays[page] }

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
      canvas.history = undoManager
      canvas.drawingPolicy = allowsFingerDrawing ? .anyInput : .default
      canvas.accessibilityLabel = pageLabel(index + 1, pageCount)
      canvas.currentHint = { [weak self] in self.map { $0.hint($0.input) } ?? "" }
      canvas.accessibilityIdentifier = "ink.page.\(index)"
      if let stored = session.drawing(page: index) { overlay.show(storedDrawing: stored) }

      toolPicker.addObserver(canvas)
      if !isStopped { toolPicker.setVisible(!isCovered, forFirstResponder: canvas) }
      // After PDFKit finished putting the page on screen.
      overlay.onMoveToWindow = { [weak self] in Task { self?.keepToolPicker() } }
      overlays[index] = overlay
      return overlay
    }

    /// The tool picker is visible while one of the canvases is first responder. Pages
    /// come and go while scrolling (and the note may open on a later page), so another
    /// visible page takes over when that canvas is gone.
    private func keepToolPicker() {
      // Under a sheet it would take the focus from what is typed there.
      guard !isStopped, !isCovered, !overlays.values.contains(where: { $0.canvas.isFirstResponder })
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
        case let before = overlay.stored, let drawing = overlay.storedDrawingIfUserChanged()
      else { return }
      history.record(page: overlay.pageIndex, before: before, after: overlay.stored)
      session.update(page: overlay.pageIndex, drawing: drawing, from: origin)
      historyDidChange()
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
      guard let overlay = canvasView.superview as? InkPageOverlay else { return }
      history.beginGesture(page: overlay.pageIndex)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
      history.endGesture()
      // The page was zoomed just before this stroke.
      zoomChanged()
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
