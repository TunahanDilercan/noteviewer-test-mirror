import Core
import Foundation

/// Reads an incoming file off the main actor, honoring security scope and the size limit.
enum FileLoader {
  struct LoadedFile: Sendable {
    let data: Data
    let name: String
  }

  @concurrent
  static func load(_ url: URL, maxBytes: Int) async throws -> LoadedFile {
    let isScoped = url.startAccessingSecurityScopedResource()
    defer {
      if isScoped { url.stopAccessingSecurityScopedResource() }
    }
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size <= maxBytes else { throw CoreError.tooLarge(byteCount: size, limit: maxBytes) }
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    return LoadedFile(data: data, name: url.lastPathComponent)
  }

  /// "Open in" hands us a copy in `Documents/Inbox`; remove it once it is imported.
  @concurrent
  static func removeInboxCopy(_ url: URL) async {
    guard url.pathComponents.contains("Inbox") else { return }
    try? FileManager.default.removeItem(at: url)
  }
}
