import Core
import Foundation
import Network
import ReaderKit
import SwiftUI
import Testing
import UIKit
import WebKit

/// The app's reader (`NoteWebView`, as `ReaderScreen` configures it) in a window.
@MainActor
final class HostedReader {
  let noteID: UUID
  let controller = ReaderController()
  private(set) var events: [ReaderEvent] = []
  private let window: UIWindow
  private let folder: URL

  init(
    html: String, noteID: UUID = UUID(), style: UIUserInterfaceStyle = .light
  ) async throws {
    self.noteID = noteID
    folder = FileManager.default.temporaryDirectory.appending(path: "Malicious-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let render = folder.appending(path: "render.html")
    try Data(SandboxPreparer.prepare(html).utf8).write(to: render)

    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    window = UIWindow(windowScene: scene)
    window.overrideUserInterfaceStyle = style
    let rules = try await ContentRules.offline()
    let reader = NoteWebView(
      noteID: noteID, pageZoom: 1, contentRules: rules,
      contentSecurityPolicy: SandboxPolicy.offline.contentSecurityPolicy,
      strings: ReaderStrings(ok: "OK", cancel: "Cancel", stopDialogs: "Stop"),
      controller: controller,
      reloadToken: 0, resolveRender: { _ in render },
      onEvent: { [weak self] event in self?.events.append(event) })
    window.rootViewController = UIHostingController(
      rootView: reader.ignoresSafeArea(.container, edges: .bottom))
    window.makeKeyAndVisible()
  }

  var webView: WKWebView? { window.rootViewController?.view.firstWebView }

  func close() {
    window.isHidden = true
    window.rootViewController = nil
    try? FileManager.default.removeItem(at: folder)
  }
}

/// Keeps a picture of the page with the test's results, to look at.
@MainActor
func attachPicture(of webView: WKWebView, named name: String) async throws {
  let picture = try await webView.takeSnapshot(configuration: nil)
  Attachment.record(try #require(picture.pngData()), named: name)
}

extension WKWebView {
  struct NoAnswer: Error {
    let script: String
  }

  /// What a script returns, as text. `evaluateJavaScript` waits for ever when the page is
  /// held by an alert or a loop, and one such wait stops the whole test run.
  func answer(to script: String, within limit: Duration = .seconds(15)) async throws -> String {
    let reply = Reply()
    ask(script, reply)
    let deadline = ContinuousClock.now + limit
    while ContinuousClock.now < deadline {
      if let result = reply.result { return try result.get() }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw NoAnswer(script: String(script.prefix(80)))
  }

  /// Not async on purpose: inside an async function the compiler asks for the variant that
  /// waits, which is the one that can hang.
  private func ask(_ script: String, _ reply: Reply) {
    evaluateJavaScript(script) { value, error in
      if let error {
        reply.result = .failure(error)
      } else {
        reply.result = .success(value.map { "\($0)" } ?? "")
      }
    }
  }

  @MainActor
  private final class Reply {
    var result: Result<String, any Error>?
  }
}

extension UIView {
  fileprivate var firstWebView: WKWebView? {
    if let webView = self as? WKWebView { return webView }
    for subview in subviews {
      if let found = subview.firstWebView { return found }
    }
    return nil
  }
}

/// A TCP listener on 127.0.0.1 that counts connections and keeps the first line of
/// each request for the failure message.
final class ProbeServer: @unchecked Sendable {
  private let listener: NWListener
  private let lock = NSLock()
  private var lines: [String] = []
  private var count = 0

  private init() throws {
    let parameters = NWParameters.tcp
    parameters.requiredInterfaceType = .loopback
    listener = try NWListener(using: parameters, on: .any)
  }

  static func start() async throws -> ProbeServer {
    let server = try ProbeServer()
    server.listener.newConnectionHandler = { [server] connection in
      server.lock.withLock { server.count += 1 }
      connection.start(queue: .global())
      connection.receive(minimumIncompleteLength: 1, maximumLength: 512) { data, _, _, _ in
        let line =
          data.map { String(decoding: $0, as: UTF8.self) }?
          .split(separator: "\r\n").first.map(String.init) ?? "(no data)"
        server.lock.withLock { server.lines.append(line) }
        connection.cancel()
      }
    }
    server.listener.start(queue: .global())
    for _ in 0..<50 {
      if case .ready = server.listener.state, server.listener.port != nil { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    _ = try #require(server.listener.port, "probe listener did not start")
    return server
  }

  var port: UInt16 { listener.port?.rawValue ?? 0 }
  var connectionCount: Int { lock.withLock { count } }
  var requests: [String] { lock.withLock { lines } }

  func stop() { listener.cancel() }
}
