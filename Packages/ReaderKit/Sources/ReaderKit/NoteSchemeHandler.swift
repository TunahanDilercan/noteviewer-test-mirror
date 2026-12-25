import Core
import Foundation
import WebKit

/// Serves `note://<id>/index.html` from the note's render copy, and the libraries the app
/// carries (`note://<id>/_lib/…`, see Core `OfflineLibrary`).
///
/// Every note gets its own origin, so its `localStorage` is separate from every other
/// note (docs/01 §3.1). Nothing else exists; any other path is a 404, which is what a
/// single-file note expects for resources it forgot to embed.
@MainActor
public final class NoteSchemeHandler: NSObject {
  /// The note's render copy. Async, so the app can check (and rebuild) it off the
  /// main actor before it is served.
  public typealias Resolver = @Sendable (UUID) async -> URL?

  private let resolveRender: Resolver
  private let contentSecurityPolicy: String
  private var activeTasks: Set<ObjectIdentifier> = []

  public init(contentSecurityPolicy: String, resolveRender: @escaping Resolver) {
    self.contentSecurityPolicy = contentSecurityPolicy
    self.resolveRender = resolveRender
  }

  /// Where a bundled library file is; the name comes from `OfflineLibrary.file(atPath:)`.
  nonisolated static func libraryURL(_ name: String) -> URL? {
    Bundle.module.resourceURL?.appending(path: "OfflineLibraries").appending(path: name)
  }

  private struct Resource: Sendable {
    var headers: [String: String]
    var file: @Sendable () async -> URL?
  }

  /// The note's page or a bundled library file; `nil` for every other address.
  private func resource(at url: URL) -> Resource? {
    guard let host = url.host(), let noteID = UUID(uuidString: host) else { return nil }
    if ["/", "/index.html"].contains(url.path()) {
      let resolve = resolveRender
      return Resource(
        headers: [
          "Content-Type": "text/html; charset=utf-8",
          "Content-Security-Policy": contentSecurityPolicy,
          "Cache-Control": "no-store",
          "Referrer-Policy": "no-referrer",
        ],
        file: { await resolve(noteID) })
    }
    guard let library = OfflineLibrary.file(atPath: url.path()) else { return nil }
    let file = Self.libraryURL(library.name)
    return Resource(
      headers: ["Content-Type": library.contentType, "Referrer-Policy": "no-referrer"],
      file: { file })
  }

  @concurrent
  private static func read(_ url: URL) async -> Data? {
    try? Data(contentsOf: url)
  }
}

extension NoteSchemeHandler: WKURLSchemeHandler {
  public func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
    let taskID = ObjectIdentifier(urlSchemeTask)
    guard let url = urlSchemeTask.request.url, let resource = resource(at: url) else {
      urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
      return
    }

    activeTasks.insert(taskID)
    Task {
      var data: Data?
      if let fileURL = await resource.file() { data = await Self.read(fileURL) }
      guard activeTasks.remove(taskID) != nil else { return }
      guard
        let data,
        let response = HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: "HTTP/1.1",
          headerFields: resource.headers.merging(["Content-Length": String(data.count)]) { $1 })
      else {
        urlSchemeTask.didFailWithError(URLError(.cannotOpenFile))
        return
      }
      urlSchemeTask.didReceive(response)
      urlSchemeTask.didReceive(data)
      urlSchemeTask.didFinish()
    }
  }

  public func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
    activeTasks.remove(ObjectIdentifier(urlSchemeTask))
  }
}
