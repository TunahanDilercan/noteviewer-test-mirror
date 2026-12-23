import Foundation
import Testing

@testable import Core

/// `samples/corpus`: each file goes through the real import path (`DocumentPreparer`)
/// and must give the title, language and network flag in `expectations.json`.
@Suite("Sample corpus")
struct CorpusTests {
  /// Where a real export came from (docs/12 steps 0.7 and 1.8).
  struct Source: Decodable, Sendable {
    /// e.g. "Claude (claude.ai web)", "ChatGPT iOS app", "Gemini Canvas".
    var tool: String
    /// The note's language as the user asked for it, e.g. "tr".
    var language: String
    /// How the file left the AI tool, e.g. "Canvas › Share › Download HTML".
    var exportPath: String
    /// Day it was collected, "YYYY-MM-DD".
    var collectedOn: String
  }

  struct Expectation: Decodable, CustomTestStringConvertible, Sendable {
    var file: String
    /// "hand-written look-alike" or "real export".
    var origin: String
    var source: Source?
    var title: String
    var language: String
    var requiresNetwork: Bool
    var addsViewport: Bool
    var pasted: Bool
    var fallbackLanguage: String?
    var contains: String?
    var notContains: String?
    /// Needs a legacy single-byte encoding (Windows-1254). Not every Foundation has
    /// one; where it is missing the test is reported as skipped.
    var legacyEncoding: Bool

    var testDescription: String { file }
  }

  private struct Manifest: Decodable {
    var samples: [Expectation]
  }

  static let directory = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "samples/corpus")

  static let expectations: [Expectation] = {
    let url = directory.appending(path: "expectations.json")
    guard let data = try? Data(contentsOf: url),
      let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
    else { return [] }
    return manifest.samples
  }()

  @Test("Every sample says where it came from; real exports name tool, language and path")
  func originsAreRecorded() {
    for sample in Self.expectations {
      #expect(Self.origins.contains(sample.origin), "\(sample.file): origin \(sample.origin)")
      guard sample.origin == "real export" else { continue }
      let source = sample.source
      let fields = [
        source?.tool, source?.language, source?.exportPath, source?.collectedOn,
      ]
      #expect(
        fields.allSatisfy { !($0 ?? "").isEmpty },
        "\(sample.file): a real export needs tool, language, export path and date")
    }
  }

  static let origins: Set<String> = ["hand-written look-alike", "real export"]

  @Test("Every corpus file has an expectation")
  func everyFileIsListed() throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: Self.directory.path())
      .filter { $0 != "expectations.json" && !$0.hasPrefix(".") }
    #expect(!Self.expectations.isEmpty, "expectations.json missing or unreadable")
    #expect(Set(files) == Set(Self.expectations.map(\.file)))
  }

  /// Whether this Foundation decodes Windows-1254. Checked at run time: Apple's does,
  /// and so does Linux's with Swift 6.3 (older Linux toolchains did not).
  static let decodesLegacyEncodings =
    String(data: Data([0xFD]), encoding: .windowsCP1254) == "\u{131}"

  @Test("Imports as expected", arguments: expectations.filter { !$0.legacyEncoding })
  func importsAsExpected(_ sample: Expectation) throws {
    try check(sample)
  }

  /// A separate test, so a Foundation without the encoding reports these files as
  /// skipped instead of passing them silently.
  @Test(
    "Imports with a legacy encoding",
    .enabled(if: decodesLegacyEncodings, "this Foundation has no Windows-1254"),
    arguments: expectations.filter(\.legacyEncoding))
  func importsLegacyEncoding(_ sample: Expectation) throws {
    try check(sample)
  }

  private func check(_ sample: Expectation) throws {
    let data = try Data(contentsOf: Self.directory.appending(path: sample.file))
    let payload: ImportPayload =
      sample.pasted
      ? .text(String(decoding: data, as: UTF8.self)) : .file(data, filename: sample.file)
    let prepared = try DocumentPreparer.prepare(
      payload,
      fallbackEncodings: DocumentDecoder.legacyFallbacks(forLanguageCode: sample.fallbackLanguage))

    #expect(prepared.title == sample.title)
    #expect(prepared.language == sample.language)
    #expect(prepared.requiresNetwork == sample.requiresNetwork)
    #expect(prepared.render.contains("Content-Security-Policy"))
    // Exactly one viewport: the note's own, or the one the sandbox adds.
    let viewports = prepared.render.components(separatedBy: "name=\"viewport\"").count - 1
    #expect(viewports == 1)
    let source = String(decoding: data, as: UTF8.self)
    #expect(source.contains("name=\"viewport\"") != sample.addsViewport)
    if let text = sample.contains { #expect(prepared.render.contains(text)) }
    if let text = sample.notContains { #expect(!prepared.render.contains(text)) }
    if !sample.pasted {
      #expect(prepared.original == data, "the original stays byte for byte")
    }
  }
}
