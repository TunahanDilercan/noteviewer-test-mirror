import Core
import Foundation
import SwiftUI
import WebKit

/// Things the reader reports to the screen that hosts it.
public enum ReaderEvent: Equatable, Sendable {
  /// The document finished loading.
  case loaded
  /// The user tapped an external link; the host asks before opening it and hands it to
  /// the system only after Open. The reader itself never loads it.
  case externalLinkRequested(URL)
  /// WebKit's content process died (memory, crash). The host offers a reload.
  case contentProcessTerminated
  /// The document could not be loaded.
  case failed
}

/// Localized texts the reader needs for JavaScript dialogs. ReaderKit has no catalogs
/// of its own (docs/13 §1); the app passes these in.
public struct ReaderStrings: Sendable {
  public var ok: String
  public var cancel: String
  /// Offered when dialogs keep coming back quickly (`DialogLimiter`).
  public var stopDialogs: String

  public init(ok: String, cancel: String, stopDialogs: String) {
    self.ok = ok
    self.cancel = cancel
    self.stopDialogs = stopDialogs
  }
}

/// Lets the host screen reach the live web view (find, reload) without owning it.
@Observable
@MainActor
public final class ReaderController {
  private(set) weak var webView: WKWebView?
  /// Kept while scrolling, so the place can still be saved after SwiftUI has already
  /// removed the web view (leaving the reader, switching notes).
  @ObservationIgnored private var lastKnownOffset: Double = 0
  @ObservationIgnored private var lastOffset = LastOffset()
  @ObservationIgnored private var scrollObservation: NSKeyValueObservation?

  public init() {}

  /// Connects the controller to a web view (done by `NoteWebView`; public for tests
  /// that render a page without the SwiftUI view).
  public func attach(_ webView: WKWebView) {
    guard webView !== self.webView else { return }
    self.webView = webView
    scrollObservation = webView.scrollView.observe(\.contentOffset, options: [.initial, .new]) {
      [weak self] scrollView, _ in
      MainActor.assumeIsolated {
        let offset = Double(scrollView.contentOffset.y)
        self?.lastKnownOffset = offset
        self?.lastOffset.moved(to: offset, at: .now)
      }
    }
  }

  /// Shows the system find bar over the note.
  public func showFind() {
    webView?.findInteraction?.presentFindNavigator(showingReplace: false)
  }

  /// Renders the note as a paginated PDF (A4 or US Letter), like printing it, once it
  /// has finished drawing itself. A poster becomes one page of its own size.
  /// Nil when there is no web view, the page is loading or does not answer, or the
  /// layout produced no pages (or far too many).
  public func pagedPDF(paper: PaperSize = .preferred()) async -> Data? {
    guard let webView, await webView.responds(), !webView.isLoading else { return nil }
    await webView.settles()
    await webView.keepsColoursOnPaper()
    // The wait can end because the page is stuck or was left.
    guard await webView.responds(), !webView.isLoading else { return nil }
    if let size = await webView.posterSize(), let poster = await webView.posterPDF(size) {
      return poster
    }
    return PagedPDFRenderer.render(webView, paper: paper)
  }

  /// Vertical reading position in points, for "continue where you left off". The last
  /// known value once the web view is gone (never a misleading 0).
  public var scrollOffset: Double {
    webView.map { Double($0.scrollView.contentOffset.y) } ?? lastKnownOffset
  }

  /// Where the reader was when the page's process died.
  public var offsetBeforeCrash: Double { lastOffset.beforeCrash(at: .now) }

  /// A page being loaded again (it can also reload itself) is not ready to be laid out.
  public var isLoading: Bool { webView?.isLoading ?? false }

  /// Scrolls toward a saved reading position and reports whether it was reached. A
  /// page that is not laid out yet, or not tall enough yet, is not "done": the caller
  /// tries again (`ScrollRestorer`) and keeps the saved value meanwhile.
  public func restoreScroll(to offset: Double) -> ScrollAttempt {
    guard let scrollView = webView?.scrollView, scrollView.bounds.height > 0,
      scrollView.contentSize.height > 0
    else { return .notReady }
    // The end of the page scrolls clear of the home indicator, which covers the view's edge.
    let bottom = scrollView.adjustedContentInset.bottom
    let maxY = max(0, scrollView.contentSize.height + bottom - scrollView.bounds.height)
    let y = min(CGFloat(offset), maxY)
    scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: false)
    return Double(y) >= offset - 1 ? .reached : .stoppedShort(at: Double(y))
  }

  /// The share of the note above the reader's eyes at a scroll offset (`scrollOffset` or a
  /// saved one). Nil while the page has no layout to measure.
  public func place(atOffset offset: Double) -> ReadingPlace? {
    guard let layout else { return nil }
    return ReadingPlace(
      offset: offset + layout.top, viewportHeight: layout.viewport, contentHeight: layout.content)
  }

  /// Puts a place at the top of the screen, as far as the page can scroll.
  public func scroll(to place: ReadingPlace) -> ScrollAttempt {
    guard let scrollView = webView?.scrollView, let layout else { return .notReady }
    let y = place.offset(viewportHeight: layout.viewport, contentHeight: layout.content)
    scrollView.setContentOffset(
      CGPoint(x: scrollView.contentOffset.x, y: y - layout.top), animated: false)
    return .reached
  }

  /// The part of the page not covered by the bars: an offset of `-top` shows its start.
  private var layout: (top: Double, viewport: Double, content: Double)? {
    guard let scrollView = webView?.scrollView else { return nil }
    let insets = scrollView.adjustedContentInset
    let viewport = scrollView.bounds.height - insets.top - insets.bottom
    guard viewport > 0, scrollView.contentSize.height > 0 else { return nil }
    return (Double(insets.top), Double(viewport), Double(scrollView.contentSize.height))
  }
}

/// The sandboxed reader for one note (docs/13 §8):
/// note:// scheme handler + offline CSP header + content blocker + no WebRTC
/// (`PeerConnectionBlock`, with a known gap) + per-note data store without a way out (`NetworkBlock`), no
/// JavaScript bridge, navigation limited by `NavigationPolicy`.
///
/// One instance per note: give it `.id(noteID)` so a different note creates a new web
/// view with that note's data store.
public struct NoteWebView: UIViewRepresentable {
  public let noteID: UUID
  public let pageZoom: Double
  public let contentRules: WKContentRuleList
  public let contentSecurityPolicy: String
  public let strings: ReaderStrings
  public let controller: ReaderController
  /// Increment to reload the document (after a crash or a reset).
  public let reloadToken: Int
  public let resolveRender: NoteSchemeHandler.Resolver
  public let onEvent: @MainActor (ReaderEvent) -> Void

  public init(
    noteID: UUID,
    pageZoom: Double,
    contentRules: WKContentRuleList,
    contentSecurityPolicy: String,
    strings: ReaderStrings,
    controller: ReaderController,
    reloadToken: Int,
    resolveRender: @escaping NoteSchemeHandler.Resolver,
    onEvent: @escaping @MainActor (ReaderEvent) -> Void
  ) {
    self.noteID = noteID
    self.pageZoom = pageZoom
    self.contentRules = contentRules
    self.contentSecurityPolicy = contentSecurityPolicy
    self.strings = strings
    self.controller = controller
    self.reloadToken = reloadToken
    self.resolveRender = resolveRender
    self.onEvent = onEvent
  }

  public func makeCoordinator() -> ReaderCoordinator {
    ReaderCoordinator(parent: self)
  }

  public func makeUIView(context: Context) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = NoteWebData.store(for: noteID)
    configuration.setURLSchemeHandler(
      NoteSchemeHandler(
        contentSecurityPolicy: contentSecurityPolicy, resolveRender: resolveRender),
      forURLScheme: NavigationPolicy.scheme)
    configuration.userContentController.add(contentRules)
    configuration.userContentController.addUserScript(PeerConnectionBlock.userScript())
    configuration.userContentController.addUserScript(context.coordinator.clickGuard.userScript())
    configuration.defaultWebpagePreferences.allowsContentJavaScript = true
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
    configuration.allowsInlineMediaPlayback = true
    configuration.mediaTypesRequiringUserActionForPlayback = .all
    configuration.dataDetectorTypes = []

    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.navigationDelegate = context.coordinator
    webView.uiDelegate = context.coordinator
    webView.allowsLinkPreview = false
    webView.allowsBackForwardNavigationGestures = false
    webView.isFindInteractionEnabled = true
    webView.pageZoom = pageZoom
    #if DEBUG
    webView.isInspectable = true
    #endif
    controller.attach(webView)
    context.coordinator.load(webView, token: reloadToken)
    return webView
  }

  public func updateUIView(_ webView: WKWebView, context: Context) {
    context.coordinator.parent = self
    controller.attach(webView)
    if webView.pageZoom != pageZoom { webView.pageZoom = pageZoom }
    if context.coordinator.loadedToken != reloadToken {
      context.coordinator.load(webView, token: reloadToken)
    }
  }
}
