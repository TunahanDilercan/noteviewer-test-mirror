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

/// One thing to save. Usually one file; for shared text, every text that came along, because
/// only one of them has to be the page.
struct SharedItem {
  let providers: [NSItemProvider]
  /// Kept after a failed write, so that Try Again does not have to read it again.
  var payload: SharedPayload?
}

/// Reads the shared attachments and hands them to the app through the App Group inbox.
/// Decoding, checking and writing run off the main actor: a large page takes seconds, and
/// the sheet must keep saying "Saving" meanwhile.
enum ShareIntake {
  static let maxBytes = DocumentDecoder.defaultMaxBytes

  /// The app's inbox, or `nil` when the App Group cannot be reached.
  static var appInbox: InboxService? {
    let groupID = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String
    return groupID.flatMap(InboxService.appGroup)
  }

  private static var fallbackEncodings: [String.Encoding] {
    DocumentDecoder.legacyFallbacks(
      forLanguageCode: Locale.current.language.languageCode?.identifier)
  }

  /// Every HTML file is a note of its own. A text sent along with files is a message about
  /// them, so texts count only when there is no file.
  @MainActor
  static func items(in items: [NSExtensionItem]) -> [SharedItem] {
    let providers = items.flatMap { $0.attachments ?? [] }
    let files = providers.filter { $0.offers(.html) || $0.offers(.fileURL) }
    if !files.isEmpty { return files.map { SharedItem(providers: [$0]) } }
    let texts = providers.filter { $0.offers(.plainText) }
    return texts.isEmpty ? [] : [SharedItem(providers: texts)]
  }

  /// The first content of the item that can become a note. A selection shared as rich text
  /// is a piece of HTML, while its plain text can be the whole page, so both are tried.
  @MainActor
  static func read(_ item: SharedItem) async throws(ShareIntakeError) -> SharedPayload {
    var refusal: ShareIntakeError?
    var hasUnread = false
    for provider in item.providers {
      for type in [UTType.html, .plainText] where provider.offers(type) {
        do {
          guard let data = try await SharedContent.load(provider, type: type, maxBytes: maxBytes)
          else {
            hasUnread = true
            continue
          }
          let payload = try await decoded(data, type: type, name: provider.suggestedName)
          try await validate(payload)
          return payload
        } catch {
          // The plain text knows better what a shared message is than its rich text does.
          refusal = error
        }
      }
    }
    for provider in item.providers where provider.offers(.fileURL) {
      do {
        guard let file = try await SharedContent.loadFile(provider, maxBytes: maxBytes) else {
          hasUnread = true
          continue
        }
        let type = SharedContent.kind(of: file.url) ?? .html
        let name = provider.suggestedName ?? file.url.lastPathComponent
        let payload = try await decoded(file.data, type: type, name: name)
        try await validate(payload)
        return payload
      } catch {
        refusal = error
      }
    }
    // What did not arrive may have been the page: trying again can still help.
    throw hasUnread ? .readFailed : refusal ?? .nothingSupported
  }

  /// Applies the app's own import rules before anything is handed over, so a message
  /// or an AI answer without a page is refused here instead of being "saved" and then
  /// silently dropped by the app (review finding 1).
  @concurrent
  private static func validate(_ payload: SharedPayload) async throws(ShareIntakeError) {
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
  static func deliver(
    _ payload: SharedPayload, to inbox: InboxService?
  ) async throws(ShareIntakeError) {
    guard let inbox else { throw .inboxUnavailable }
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

  private static func decoded(
    _ data: Data, type: UTType, name: String?
  ) async throws(ShareIntakeError) -> SharedPayload {
    guard data.count <= maxBytes else { throw .tooLarge }
    guard type == .plainText else {
      return SharedPayload(kind: .file(data, filename: name.map(htmlName)))
    }
    return SharedPayload(kind: .text(try await text(from: data)))
  }

  private static func htmlName(_ name: String) -> String {
    let lowered = name.lowercased()
    return lowered.hasSuffix(".html") || lowered.hasSuffix(".htm") ? name : name + ".html"
  }
}

extension NSItemProvider {
  fileprivate func offers(_ type: UTType) -> Bool {
    hasItemConformingToTypeIdentifier(type.identifier)
  }
}
