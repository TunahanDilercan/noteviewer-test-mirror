import Foundation
import OSLog
import UniformTypeIdentifiers

/// Gets the bytes of one shared attachment. Apps hand files over in different ways, and one
/// way can fail where another works, so all three of the system's are tried in turn. The item
/// comes first: when an app gives only its file's address, the others return that address as
/// if it were the text of the page.
enum SharedContent {
  private enum Route: String, CaseIterable, Sendable { case item, data, file }

  private struct Missing: Error {}

  private static let log = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "ShareExtension", category: "Share")

  /// `nil` when nothing arrived: still downloading, or the other app is gone.
  @MainActor
  static func load(
    _ provider: NSItemProvider, type: UTType, maxBytes: Int
  ) async throws(ShareIntakeError) -> Data? {
    for route in Route.allCases {
      do {
        return try await load(provider, type: type, by: route, maxBytes: maxBytes)
      } catch ShareIntakeError.tooLarge {
        throw .tooLarge
      } catch {
        // Codes only: a description could name the user's note.
        let codes = codes(of: error)
        log.error(
          "\(type.identifier, privacy: .public) by \(route.rawValue, privacy: .public): \(codes, privacy: .public)"
        )
      }
    }
    return nil
  }

  /// The file behind an address, for apps that hand over nothing but where their file is.
  /// `nil` when it could not be read.
  @MainActor
  static func loadFile(
    _ provider: NSItemProvider, maxBytes: Int
  ) async throws(ShareIntakeError) -> (data: Data, url: URL)? {
    let type = UTType.fileURL.identifier
    do {
      let file: (data: Data, url: URL) = try await withCheckedThrowingContinuation { continuation in
        provider.loadItem(forTypeIdentifier: type) { @Sendable item, error in
          continuation.resume(
            with: Result {
              let written = (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
              guard let url = item as? URL ?? written else { throw error ?? Missing() }
              guard kind(of: url) != nil else { throw ShareIntakeError.nothingSupported }
              return (try contents(of: url, maxBytes: maxBytes), url)
            })
        }
      }
      return file
    } catch ShareIntakeError.tooLarge {
      throw .tooLarge
    } catch ShareIntakeError.nothingSupported {
      throw .nothingSupported
    } catch {
      let codes = codes(of: error)
      log.error("\(type, privacy: .public) by address: \(codes, privacy: .public)")
      return nil
    }
  }

  @MainActor
  private static func load(
    _ provider: NSItemProvider, type: UTType, by route: Route, maxBytes: Int
  ) async throws -> Data {
    try await withCheckedThrowingContinuation { continuation in
      switch route {
      case .data:
        _ = provider.loadDataRepresentation(for: type) { @Sendable data, error in
          continuation.resume(with: result(data, error))
        }
      case .file:
        // The file is gone as soon as this closure returns.
        _ = provider.loadFileRepresentation(for: type) { @Sendable url, _, error in
          continuation.resume(
            with: Result {
              guard let url else { throw error ?? Missing() }
              return try contents(of: url, maxBytes: maxBytes)
            })
        }
      case .item:
        provider.loadItem(forTypeIdentifier: type.identifier) { @Sendable item, error in
          continuation.resume(
            with: Result {
              switch item {
              case let data as Data: return data
              case let url as URL: return try contents(of: url, maxBytes: maxBytes)
              case let text as String: return Data(text.utf8)
              default: throw error ?? Missing()
              }
            })
        }
      }
    }
  }

  /// HTML or text, going by the file's ending; nil for anything else (a photo, a PDF).
  static func kind(of url: URL) -> UTType? {
    guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
    return [UTType.html, .plainText].first { type.conforms(to: $0) }
  }

  private static func result(_ data: Data?, _ error: (any Error)?) -> Result<Data, any Error> {
    if let data { .success(data) } else { .failure(error ?? Missing()) }
  }

  /// Never reads a file that is too large into the little memory an extension has.
  private static func contents(of url: URL, maxBytes: Int) throws -> Data {
    guard url.isFileURL else { throw Missing() }
    let isScoped = url.startAccessingSecurityScopedResource()
    defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size <= maxBytes else { throw ShareIntakeError.tooLarge }
    return try Data(contentsOf: url)
  }

  private static func codes(of error: any Error) -> String {
    let outer = error as NSError
    let all = [outer] + outer.underlyingErrors.map { $0 as NSError }
    return all.map { "\($0.domain) \($0.code)" }.joined(separator: " < ")
  }
}
