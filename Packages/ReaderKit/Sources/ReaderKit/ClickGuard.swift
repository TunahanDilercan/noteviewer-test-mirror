import Foundation
import WebKit

/// Keeps WebKit from ever navigating to an outside link, so nothing connects before the
/// user chose Open.
///
/// WebKit connects to a link's host as soon as a navigation to it starts, while the
/// navigation delegate is still deciding (seen in CI run 47701864290: a scripted
/// `link.click()` reached the probe once, with no HTTP request). A host name can carry
/// data, so even that connection leaks. Cancelling in the delegate is too late.
///
/// So a click on a link that leads outside (`http(s)`, `mailto`, `tel`, `sms`) never
/// reaches WebKit's link handling:
/// - From a script (`isTrusted == false`), or inside a frame: cancelled, nothing else.
/// - From the user (tap, keyboard, VoiceOver) in the note itself: cancelled, and the
///   frame is pointed at `note://open-link/?t=<token>&u=<target>` instead. That URL is
///   our own scheme (no network); the navigation delegate cancels it, checks the token
///   and asks "Open this link?". Only after Open does the system get the target.
///
/// The token is what makes a request the user's: the script runs in its own content
/// world, so the page can neither see the token nor call the script. Each token works
/// once; the app hands the next one to the script (`evaluateJavaScript` into that world,
/// app to page only). Not a JavaScript bridge (docs/13 §8): there is no message handler
/// and the page has no way to call the app.
///
/// A page can still click where this script does not hear it; `NavigationPolicy` refuses
/// those navigations and `NetworkBlock` keeps their connection on the device.
@MainActor
public final class ClickGuard {
  static let worldName = "note-click-guard"
  /// Also read by `Request`, which is not tied to the main actor.
  nonisolated static let requestHost = "open-link"
  static let world = WKContentWorld.world(name: worldName)

  /// The token the next request must carry; nil until the page has loaded.
  private(set) var token: String?

  public init() {}

  public func userScript() -> WKUserScript {
    WKUserScript(
      source: Self.source, injectionTime: .atDocumentStart, forMainFrameOnly: false,
      in: Self.world)
  }

  /// A navigation to `note://open-link/…`: always cancelled by the caller. Returns the
  /// outside target when the request carries the current token (and uses it up).
  func target(ofRequest url: URL, isMainFrame: Bool, in webView: WKWebView) -> URL? {
    guard let request = Request(url) else { return nil }
    guard isMainFrame, let token, request.token == token else { return nil }
    handOutToken(to: webView)
    return request.target
  }

  /// Gives the script in the loaded page a fresh token (after loading and after each
  /// request), so a token seen by the page is already useless.
  func handOutToken(to webView: WKWebView) {
    let next = UUID().uuidString
    token = next
    webView.evaluateJavaScript(
      "globalThis.__noteClickGuard?.useToken(\"\(next)\"); true", in: nil, in: Self.world
    ) { _ in }
  }

  /// No token while a new document loads: requests are ignored until it has loaded.
  func forgetToken() {
    token = nil
  }

  /// A parsed `note://open-link/?t=<token>&u=<target>`.
  struct Request: Equatable {
    let token: String
    let target: URL

    init?(_ url: URL) {
      guard url.scheme?.lowercased() == NavigationPolicy.scheme,
        url.host()?.lowercased() == ClickGuard.requestHost,
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
        let token = items.first(where: { $0.name == "t" })?.value, !token.isEmpty,
        let raw = items.first(where: { $0.name == "u" })?.value,
        let target = URL(string: raw),
        let scheme = target.scheme?.lowercased(),
        NavigationPolicy.externalSchemes.contains(scheme)
      else { return nil }
      self.token = token
      self.target = target
    }

    /// True for any `note://open-link/` URL, valid or not (always cancelled).
    static func isRequest(_ url: URL?) -> Bool {
      url?.scheme?.lowercased() == NavigationPolicy.scheme
        && url?.host()?.lowercased() == ClickGuard.requestHost
    }
  }

  static let source = """
    (() => {
      const outside = /^(https?|mailto|tel|sms):/i;
      let token = null;
      globalThis.__noteClickGuard = { useToken(next) { token = next; } };
      const linkTarget = (node) => {
        const tag = node && node.tagName && String(node.tagName).toLowerCase();
        if (tag !== "a" && tag !== "area") return undefined;
        let href = node.href;
        if (href && typeof href === "object") href = href.animVal || href.baseVal;
        if (!href) return null;
        try { return new URL(href, document.baseURI).href; } catch (e) { return null; }
      };
      window.addEventListener("click", (event) => {
        let href;
        for (const node of event.composedPath()) {
          href = linkTarget(node);
          if (href !== undefined) break;
        }
        if (!href || !outside.test(href)) return;
        event.preventDefault();
        if (!event.isTrusted || window !== window.top || !token) return;
        const used = token;
        token = null;
        location.assign(
          "note://open-link/?t=" + encodeURIComponent(used) + "&u=" + encodeURIComponent(href));
      }, true);
      // Newer WebKit announces the request below to the page, token included. A page that
      // stops it there would hold a token that still works. Capturing, because capturing
      // listeners go first; among those, the one added first.
      globalThis.navigation?.addEventListener("navigate", (event) => {
        if (String(event.destination?.url).startsWith("note://open-link/")) {
          event.stopImmediatePropagation();
        }
      }, true);
    })();
    """
}
