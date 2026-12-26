import Core
import Foundation
import Testing

@testable import HTMLAIViewer

/// The note behind a link, from a server that only these tests have.
@Suite("Notes from a link", .serialized)
struct SharedNoteLoaderTests {
  private static let page = Data("<!DOCTYPE html><title>Heart</title><p>Hello</p>".utf8)

  private func load(_ code: String, maxBytes: Int = 1000) async throws -> Data {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [Server.self]
    let url = try #require(URL(string: "https://notes.test/n/\(code)/"))
    let link = try #require(SharedNoteLink(url, host: "notes.test", path: "/n/"))
    return try await SharedNoteLoader(configuration: configuration, maxBytes: maxBytes).load(link)
  }

  @Test("The bytes arrive as they are")
  func loads() async throws {
    #expect(try await load("heart") == Self.page)
  }

  @Test(
    "A missing page, another kind of file and a redirect are refused",
    arguments: ["missing", "picture", "moved"])
  func refuses(code: String) async {
    await #expect(throws: SharedNoteLoader.Refused.self) { try await load(code) }
  }

  @Test(
    "Too much is refused, also when the length is not announced", arguments: ["heart", "silent"])
  func limits(code: String) async {
    await #expect(throws: CoreError.self) {
      try await load(code, maxBytes: Self.page.count - 1)
    }
  }

  @Test("The first tap adds the note, the second opens it without the internet")
  @MainActor
  func library() async throws {
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory([]), router: router)
    let url = try #require(URL(string: "https://notes.test/n/heart/"))
    let link = try #require(SharedNoteLink(url, host: "notes.test", path: "/n/"))

    model.loadSharedNote = { _ in throw URLError(.notConnectedToInternet) }
    _ = await model.find(.link(link))
    #expect(model.notes.isEmpty)
    #expect(router.presentedError != nil)
    router.presentedError = nil

    model.loadSharedNote = { _ in Self.page }
    _ = await model.find(.link(link))
    #expect(model.notes.map(\.title) == ["Heart"])
    let added = try #require(router.selectedNoteID)

    model.loadSharedNote = { _ in throw URLError(.notConnectedToInternet) }
    let (again, _) = await model.find(.link(link))
    #expect(again?.id == added)
    #expect(model.notes.count == 1)
    #expect(router.presentedError == nil)
    #expect(!model.isReceivingLink)
  }

  @Test("One link is one note")
  func deliveryID() throws {
    func id(_ address: String) throws -> UUID {
      let url = try #require(URL(string: address))
      return try #require(SharedNoteLink(url, host: "notes.test", path: "/n/")).deliveryID
    }
    #expect(try id("https://notes.test/n/heart") == id("https://notes.test/n/heart/?a=1"))
    #expect(try id("https://notes.test/n/heart") != id("https://notes.test/n/heart2"))
  }

  private final class Server: URLProtocol {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
      guard let url = request.url, let client else { return }
      let code = url.pathComponents.dropLast().last ?? ""
      var headers = ["Content-Type": code == "picture" ? "image/png" : "text/html; charset=utf-8"]
      if code != "silent" { headers["Content-Length"] = "\(SharedNoteLoaderTests.page.count)" }
      let status = code == "missing" ? 404 : code == "moved" ? 301 : 200
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
      else { return }
      if code == "moved", let next = URL(string: "https://notes.test/n/heart/note.html") {
        client.urlProtocol(
          self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response)
      }
      client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client.urlProtocol(self, didLoad: SharedNoteLoaderTests.page)
      client.urlProtocolDidFinishLoading(self)
    }
  }
}
