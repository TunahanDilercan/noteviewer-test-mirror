import Core
import CryptoKit
import Foundation

/// Fetches the note behind a link the user tapped. The app asks its own site and nothing
/// else, keeps no cookies and follows no redirect. The note then goes the way of every other
/// file: what it contains gets no network.
struct SharedNoteLoader: Sendable {
  /// No page of ours: gone, moved or another kind of file.
  struct Refused: Error {}

  private let session: URLSession
  private let maxBytes: Int

  init(
    configuration: URLSessionConfiguration = .ephemeral,
    maxBytes: Int = DocumentDecoder.defaultMaxBytes
  ) {
    configuration.httpShouldSetCookies = false
    configuration.httpCookieAcceptPolicy = .never
    configuration.urlCredentialStorage = nil
    configuration.timeoutIntervalForRequest = 20
    configuration.timeoutIntervalForResource = 60
    session = URLSession(configuration: configuration)
    self.maxBytes = maxBytes
  }

  @concurrent
  func load(_ link: SharedNoteLink) async throws -> Data {
    defer { session.finishTasksAndInvalidate() }
    let (bytes, response) = try await session.bytes(from: link.file, delegate: NoRedirect())
    guard let response = response as? HTTPURLResponse, response.statusCode == 200,
      response.mimeType == "text/html"
    else { throw Refused() }
    let announced = Int(response.expectedContentLength)
    guard announced <= maxBytes else {
      throw CoreError.tooLarge(byteCount: announced, limit: maxBytes)
    }
    var page = Data()
    page.reserveCapacity(max(0, announced))
    // The announced length can be missing or wrong.
    for try await byte in bytes {
      guard page.count < maxBytes else {
        throw CoreError.tooLarge(byteCount: page.count + 1, limit: maxBytes)
      }
      page.append(byte)
    }
    return page
  }

  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
      nil
    }
  }
}

extension SharedNoteLink {
  /// The links of this build: `SHARED_NOTE_HOST` and `SHARED_NOTE_PATH` in Config.
  init?(_ url: URL) {
    let info = Bundle.main.infoDictionary
    self.init(
      url, host: info?["SharedNoteHost"] as? String ?? "",
      path: info?["SharedNotePath"] as? String ?? "")
  }

  /// Always the same for one link, so tapping it again opens the note that is there.
  var deliveryID: UUID {
    let hash = Array(SHA256.hash(data: Data("shared-note:\(code)".utf8)))
    return UUID(
      uuid: (
        hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
        hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]
      ))
  }
}
