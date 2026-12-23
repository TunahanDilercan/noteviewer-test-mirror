import Network
import WebKit

/// The last layer: a note's web data store sends every connection to a proxy that is not
/// there, and may not go around it.
///
/// WebKit connects to a link's host as soon as the link is followed, before any delegate
/// is asked and without looking at the CSP or the content rules
/// (`HTMLAnchorElement::handleClick`). `ClickGuard` keeps clicks away from that code, but
/// a page can click where the guard has no ears: a link that is not in the document, one
/// in a closed shadow tree, or a document it opened anew. With this the host name does
/// not leave the device either.
///
/// Not covered: WebRTC, which does not use the store's network session
/// (`PeerConnectionBlock`), and the device itself (`127.0.0.1` may skip proxies).
@MainActor
enum NetworkBlock {
  static func apply(to store: WKWebsiteDataStore) {
    store.proxyConfigurations = [deadEnd]
  }

  /// Port 9 ("discard") on this device: nothing listens there.
  static var deadEnd: ProxyConfiguration {
    var proxy = ProxyConfiguration(
      httpCONNECTProxy: .hostPort(host: .ipv4(.loopback), port: 9))
    proxy.allowFailover = false
    return proxy
  }
}
