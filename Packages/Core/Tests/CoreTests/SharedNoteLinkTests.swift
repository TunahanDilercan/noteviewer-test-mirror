import Foundation
import Testing

@testable import Core

@Suite("Links to shared notes")
struct SharedNoteLinkTests {
  private func link(
    _ address: String, host: String = "www.example.com", path: String = "/n/"
  )
    throws -> SharedNoteLink?
  {
    SharedNoteLink(try #require(URL(string: address)), host: host, path: path)
  }

  @Test(
    "Opens the note beside the page",
    arguments: [
      "https://www.example.com/n/heart", "https://www.example.com/n/heart/",
      "HTTPS://WWW.EXAMPLE.COM/n/heart/", "https://www.example.com/n/heart/?from=chat#part",
    ])
  func opens(address: String) throws {
    let link = try #require(try link(address))
    #expect(link.code == "heart")
    #expect(link.file.absoluteString == "https://www.example.com/n/heart/note.html")
  }

  @Test(
    "Every other address is left alone",
    arguments: [
      "http://www.example.com/n/heart/", "file:///n/heart/", "note://www.example.com/n/heart/",
      "https://example.com/n/heart/", "https://www.example.com.evil.test/n/heart/",
      "https://www.example.com@evil.test/n/heart/", "https://me@www.example.com/n/heart/",
      "https://www.example.com:8443/n/heart/", "https://www.example.com/",
      "https://www.example.com/n/",
      "https://www.example.com/N/heart/", "https://www.example.com/n/heart/note.html",
      "https://www.example.com/n/../privacy", "https://www.example.com/n/%2e%2e/",
      "https://www.example.com/n/a%2Fb/", "https://www.example.com/n//",
      "https://www.example.com/n/k%C3%A2lp/",
    ])
  func refuses(address: String) throws {
    #expect(try link(address) == nil)
  }

  @Test("A code has a limit, and a build without a host takes no links")
  func limits() throws {
    let long = String(repeating: "a", count: 64)
    #expect(try link("https://www.example.com/n/\(long)/") != nil)
    #expect(try link("https://www.example.com/n/\(long)a/") == nil)
    #expect(try link("https://www.example.com/n/heart/", host: "") == nil)
    #expect(try link("https://www.example.com/n/heart/", path: "") == nil)
  }
}
