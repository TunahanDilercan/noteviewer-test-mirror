import Core
import Foundation
import UIKit
import WebKit

/// Navigation and UI delegate of `NoteWebView`.
///
/// Uses the async forms of the WebKit delegate methods: they have no completion-handler
/// types that could drift from the SDK's annotations and silently stop matching the
/// optional requirement (a missed `decidePolicyFor` would disable the navigation policy).
@MainActor
public final class ReaderCoordinator: NSObject {
  /// Long messages are clipped so a page cannot fill the screen with a dialog.
  static let maxDialogLength = 600

  var parent: NoteWebView
  private(set) var loadedToken: Int?
  private var isPresentingDialog = false
  private var dialogs = DialogLimiter()
  /// Routes the user's taps on outside links past WebKit (see `ClickGuard`).
  let clickGuard = ClickGuard()
  private var posterCheck: Task<Void, Never>?

  init(parent: NoteWebView) {
    self.parent = parent
  }

  func load(_ webView: WKWebView, token: Int) {
    loadedToken = token
    dialogs.reset()
    clickGuard.forgetToken()
    webView.load(URLRequest(url: NavigationPolicy.url(for: parent.noteID)))
  }

  private var policy: NavigationPolicy { NavigationPolicy(noteID: parent.noteID) }

  // MARK: - Dialogs

  private enum DialogKind {
    case alert
    case confirm
    case prompt(defaultText: String?)
  }

  private enum DialogResult {
    case dismissed
    case confirmed(text: String?)
    /// "Stop Dialogs from This Note": answered as dismissed, and no more dialogs.
    case stopped
  }

  /// Shows one dialog at a time; a second request while one is open is answered as
  /// "cancelled" so a page cannot stack dialogs. When dialogs keep coming back quickly,
  /// each also offers "Stop Dialogs from This Note" (`DialogLimiter`); after that
  /// choice the note's dialogs are answered as "cancelled" until it reloads.
  private func showDialog(
    _ message: String, kind: DialogKind, in webView: WKWebView
  ) async
    -> DialogResult
  {
    guard !isPresentingDialog, let presenter = webView.topPresenter else { return .dismissed }
    let decision = dialogs.decide(at: .now)
    guard decision != .suppress else { return .dismissed }
    isPresentingDialog = true
    defer {
      isPresentingDialog = false
      dialogs.dialogClosed(at: .now)
    }

    let text =
      message.count > Self.maxDialogLength
      ? String(message.prefix(Self.maxDialogLength)) + "…" : message
    let strings = parent.strings

    let result: DialogResult = await withCheckedContinuation { continuation in
      let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
      if case .prompt(let defaultText) = kind {
        alert.addTextField { field in field.text = defaultText }
      }
      if case .alert = kind {
      } else {
        alert.addAction(
          UIAlertAction(title: strings.cancel, style: .cancel) { _ in
            continuation.resume(returning: .dismissed)
          })
      }
      if decision == .showWithStopOption {
        alert.addAction(
          UIAlertAction(title: strings.stopDialogs, style: .destructive) { _ in
            continuation.resume(returning: .stopped)
          })
      }
      let ok = UIAlertAction(title: strings.ok, style: .default) { [weak alert] _ in
        continuation.resume(returning: .confirmed(text: alert?.textFields?.first?.text))
      }
      alert.addAction(ok)
      alert.preferredAction = ok
      presenter.present(alert, animated: true)
    }
    guard case .stopped = result else { return result }
    dialogs.stopDialogs()
    return .dismissed
  }
}

extension ReaderCoordinator: WKNavigationDelegate {
  public func webView(
    _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
  ) async -> WKNavigationActionPolicy {
    let url = navigationAction.request.url
    if let url, ClickGuard.Request.isRequest(url) {
      let fromNote =
        navigationAction.sourceFrame.isMainFrame
        && navigationAction.targetFrame?.isMainFrame == true
      if let target = clickGuard.target(ofRequest: url, isMainFrame: fromNote, in: webView) {
        parent.onEvent(.externalLinkRequested(target))
      }
      return .cancel
    }
    return policy.allows(url) ? .allow : .cancel
  }

  public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
    finish(webView)
  }

  private func finish(_ webView: WKWebView) {
    clickGuard.handOutToken(to: webView)
    parent.onEvent(.loaded)
    posterCheck?.cancel()
    posterCheck = Task { [weak webView] in
      // Once more a little later: a script may put the page together after it has loaded.
      for pause in [Duration.zero, .seconds(1.5)] {
        guard (try? await Task.sleep(for: pause)) != nil, let webView else { return }
        if await webView.showsWholePoster() { return }
      }
    }
  }

  /// A load replaced before it showed anything (the page reloaded itself) is not a
  /// failure: the one that replaced it reports.
  public func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?,
    withError error: any Error
  ) {
    if !Self.isCancellation(error) { parent.onEvent(.failed) }
  }

  /// A failure after the page started loading (the provisional case is handled above).
  /// A page that stopped itself (`window.stop()`) is on screen and usable as it is.
  public func webView(
    _ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error
  ) {
    if !Self.isCancellation(error) {
      parent.onEvent(.failed)
    } else if !webView.isLoading {
      finish(webView)
    }
  }

  nonisolated static func isCancellation(_ error: any Error) -> Bool {
    let error = error as NSError
    return error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
  }

  public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    parent.onEvent(.contentProcessTerminated)
  }
}

extension ReaderCoordinator: WKUIDelegate {
  /// `target="_blank"` and `window.open`: never a new web view (`ClickGuard` already took
  /// a tapped link).
  public func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    nil
  }

  /// No file uploads. WebKit's own panel offers the camera, which ends an app that has no
  /// camera text in its Info.plist, and a note has nowhere to send a file.
  public func webView(
    _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
    initiatedByFrame frame: WKFrameInfo
  ) async -> [URL]? {
    nil
  }

  public func webView(
    _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo
  ) async {
    _ = await showDialog(message, kind: .alert, in: webView)
  }

  public func webView(
    _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo
  ) async -> Bool {
    if case .confirmed = await showDialog(message, kind: .confirm, in: webView) { return true }
    return false
  }

  public func webView(
    _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
    defaultText: String?, initiatedByFrame frame: WKFrameInfo
  ) async -> String? {
    let result = await showDialog(prompt, kind: .prompt(defaultText: defaultText), in: webView)
    if case .confirmed(let text) = result { return text ?? "" }
    return nil
  }
}

extension UIView {
  /// The view controller that should present over this view.
  fileprivate var topPresenter: UIViewController? {
    var controller = window?.rootViewController
    while let presented = controller?.presentedViewController { controller = presented }
    return controller
  }
}
