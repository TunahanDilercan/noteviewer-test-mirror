import Core
import Foundation
import Persistence
import UniformTypeIdentifiers

/// What the share extension received, read into memory (no WebKit here).
struct SharedPayload: Sendable {
  enum Kind: Sendable {
    case file(Data, filename: String?)
    case text(String)
  }

  let kind: Kind
}

enum ShareIntakeError: Error, Equatable, Sendable {
  case nothingSupported
  case tooLarge
  /// The item can never become a note (plain message, React code…). Permanent.
  case rejected(CoreError)
  case inboxUnavailable
  /// There is a page or text, but it did not arrive (still downloading, for example).
  /// Temporary.
  case readFailed
  /// Writing to the App Group failed. Temporary: the user can try again.
  case writeFailed

  /// Whether trying again with the same item can succeed.
  var isRetryable: Bool {
    switch self {
    case .inboxUnavailable, .readFailed, .writeFailed: true
    case .nothingSupported, .tooLarge, .rejected: false
    }
  }

  init(_ error: CoreError) {
    if case .tooLarge = error { self = .tooLarge } else { self = .rejected(error) }
  }
}

/// Reads the first usable attachment and hands it to the app through the App Group inbox.
/// Decoding, checking and writing run off the main actor: a large page takes seconds, and
/// the sheet must keep saying "Saving" meanwhile.
enum ShareIntake {
  static let maxBytes = DocumentDecoder.defaultMaxBytes

  private static var fallbackEncodings: [String.Encoding] {
    DocumentDecoder.legacyFallbacks(
      forLanguageCode: Locale.current.language.languageCode?.identifier)
  }

  /// Preference order: an HTML file, then plain text.
  @MainActor
  static func read(_ items: [NSExtensionItem]) async throws(ShareIntakeError) -> SharedPayload {
    let providers = items.flatMap { $0.attachments ?? [] }
    var hasUnread = false
    for provider in providers
    where provider.hasItemConformingToTypeIdentifier(UTType.html.identifier) {
      if let data = try? await loadData(provider, type: .html) {
        return try checked(.file(data, filename: provider.suggestedName.map(htmlName)))
      }
      hasUnread = true
    }
    for provider in providers
    where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
      if let data = try? await loadData(provider, type: .plainText) {
        return try checked(.text(try await text(from: data)))
      }
      hasUnread = true
    }
    throw hasUnread ? .readFailed : .nothingSupported
  }

  /// Applies the app's own import rules before anything is handed over, so a message
  /// or an AI answer without a page is refused here instead of being "saved" and then
  /// silently dropped by the app (review finding 1).
  @concurrent
  static func validate(_ payload: SharedPayload) async throws(ShareIntakeError) {
    let content: ImportPayload
    switch payload.kind {
    case .file(let data, let filename): content = .file(data, filename: filename)
    case .text(let text): content = .text(text)
    }
    do {
      _ = try DocumentPreparer.prepare(
        content, fallbackEncodings: fallbackEncodings, maxBytes: maxBytes)
    } catch {
      throw ShareIntakeError(error)
    }
  }

  @concurrent
  static func deliver(_ payload: SharedPayload) async throws(ShareIntakeError) {
    let groupID = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String
    guard let inbox = groupID.flatMap(InboxService.appGroup) else { throw .inboxUnavailable }
    do {
      switch payload.kind {
      case .file(let data, let filename):
        try inbox.deliver(data, kind: .file, filename: filename)
      case .text(let text):
        try inbox.deliver(Data(text.utf8), kind: .text, filename: nil)
      }
    } catch {
      throw .writeFailed
    }
  }

  // MARK: - Helpers

  /// A shared `.txt` file is not always UTF-8; its letters must survive.
  @concurrent
  private static func text(from data: Data) async throws(ShareIntakeError) -> String {
    do {
      return try DocumentDecoder.decodeText(
        data, fallbackEncodings: fallbackEncodings, maxBytes: maxBytes)
    } catch {
      throw ShareIntakeError(error)
    }
  }

  private static func checked(
    _ kind: SharedPayload.Kind
  ) throws(ShareIntakeError) -> SharedPayload {
    let size: Int
    switch kind {
    case .file(let data, _): size = data.count
    case .text(let text): size = text.utf8.count
    }
    guard size <= maxBytes else { throw .tooLarge }
    return SharedPayload(kind: kind)
  }

  private static func htmlName(_ name: String) -> String {
    let lowered = name.lowercased()
    return lowered.hasSuffix(".html") || lowered.hasSuffix(".htm") ? name : name + ".html"
  }

  @MainActor
  private static func loadData(_ provider: NSItemProvider, type: UTType) async throws -> Data {
    try await withCheckedThrowingContinuation { continuation in
      _ = provider.loadDataRepresentation(for: type) { data, error in
        if let data {
          continuation.resume(returning: data)
        } else {
          continuation.resume(throwing: error ?? ShareIntakeError.nothingSupported)
        }
      }
    }
  }
}
