import Foundation
import Persistence
import SwiftData

/// In-memory note stores for tests, created one at a time. Swift Testing runs suites
/// in parallel, and creating SwiftData containers at the same moment is a suspected
/// cause of a test-process crash (signal 11) on macOS CI (run 47203796154). The app
/// itself only ever creates one container.
enum TestStores {
  private static let lock = NSLock()

  static func notes() throws -> ModelContainer {
    lock.lock()
    defer { lock.unlock() }
    return try .notes(inMemory: true)
  }
}

/// A unique temporary directory, removed when the value is deinitialized.
final class TemporaryDirectory: @unchecked Sendable {
  let url: URL

  init() {
    url = FileManager.default.temporaryDirectory
      .appending(path: "PersistenceTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit {
    try? FileManager.default.removeItem(at: url)
  }
}

enum Samples {
  static let quiz = """
    <!DOCTYPE html>
    <html lang="tr"><head><title>Mitoz Testi</title></head>
    <body><h1>Mitoz</h1><button onclick="alert('Doğru!')">A</button></body></html>
    """

  static let cdn = """
    <!doctype html><html><head><script src="https://cdn.jsdelivr.net/npm/mermaid@11"></script></head>
    <body><p>x</p></body></html>
    """
}
