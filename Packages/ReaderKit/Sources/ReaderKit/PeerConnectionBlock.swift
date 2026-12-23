import WebKit

/// Takes WebRTC away from notes. It is the one way to the network that neither of the
/// reader's other layers covers: WebKit has no CSP directive for it (`connect-src` does
/// not apply, WebKit bug 255651) and content rules only see resource loads. Asking for
/// a connection already looks up the server's name, and a name can carry data.
///
/// Runs in the page's own world before any script of the note, in the page and in each
/// frame that has a document, and the page cannot undo it there. It only removes
/// something, so it is not a JavaScript bridge.
///
/// NOT complete: WebKit runs no user script in the empty document a frame has until (or
/// instead of) its own, and a script can reach that one. Covering `contentWindow` would
/// not help, since `window[0]` reaches it too and cannot be covered. Measured by
/// `MaliciousSampleTests.webRTCIsGone`; docs/20 has what follows from it.
@MainActor
enum PeerConnectionBlock {
  static func userScript() -> WKUserScript {
    WKUserScript(
      source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)
  }

  static let source = """
    for (const name of ["RTCPeerConnection", "webkitRTCPeerConnection"]) {
      Object.defineProperty(globalThis, name, {
        value: undefined, writable: false, enumerable: false, configurable: false
      });
    }
    """
}
