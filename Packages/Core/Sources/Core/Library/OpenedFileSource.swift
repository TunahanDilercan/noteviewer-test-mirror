import Foundation

/// Classifies file-system failures and cleans up copies owned by the Open In flow.
public enum OpenedFileSource {
  /// How often a file that cannot be read is tried before it is given up.
  public static let maxReads = 3

  /// Codes that say the same thing on every try: it is gone, or it is no file.
  private static let finalCocoaCodes: Set<CocoaError.Code> = [
    .fileNoSuchFile, .fileReadNoSuchFile, .fileReadInvalidFileName, .fileReadUnsupportedScheme,
    .fileReadTooLarge,
  ]
  private static let finalPOSIXCodes: Set<Int> = Set(
    [POSIXErrorCode.ENOENT, .ENOTDIR, .EISDIR, .ENAMETOOLONG, .ELOOP].map { Int($0.rawValue) })

  /// An error that cannot change ends the import. Permission and other I/O errors can
  /// occur while the file still exists: the queue tries those again (`maxReads`), without
  /// keeping the other files waiting.
  public static func readFailure(_ error: any Error) -> OpenedFileOutcome {
    var next: NSError? = error as NSError
    // The reason is often one level down: a folder is "no permission" over EISDIR.
    for _ in 0..<4 {
      guard let error = next else { break }
      if error.domain == NSCocoaErrorDomain,
        finalCocoaCodes.contains(CocoaError.Code(rawValue: error.code))
      {
        return .rejected
      }
      if error.domain == NSPOSIXErrorDomain, finalPOSIXCodes.contains(error.code) {
        return .rejected
      }
      next = (error.userInfo[NSUnderlyingErrorKey] as? any Error).map { $0 as NSError }
    }
    return .unreadable
  }

  /// Copies an earlier run left in Documents/Inbox: the app ended before they were saved.
  /// Nothing else would ever open or remove them.
  public static func leftovers(documentsDirectory: URL) -> [URL] {
    let inbox = documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)
    let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
    let files = try? FileManager.default.contentsOfDirectory(
      at: inbox, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)
    return (files ?? []).filter { url in
      let values = try? url.resourceValues(forKeys: Set(keys))
      return values?.isRegularFile == true && values?.isSymbolicLink != true
    }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  /// Removes only regular files inside this app's Documents/Inbox. External documents,
  /// directories and symbolic links cannot be used as inbox copies.
  public static func removeInboxCopy(at url: URL, documentsDirectory: URL) {
    guard url.isFileURL, documentsDirectory.isFileURL else { return }
    let documents = documentsDirectory.resolvingSymlinksInPath().standardizedFileURL
    let inbox = documents.appending(path: "Inbox", directoryHint: .isDirectory)
    let inboxPath = inbox.pathComponents
    guard inbox.resolvingSymlinksInPath().pathComponents == inboxPath else { return }

    let copy = url.resolvingSymlinksInPath().standardizedFileURL
    let path = copy.pathComponents
    guard path.count > inboxPath.count, path.starts(with: inboxPath),
      let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
      values.isRegularFile == true, values.isSymbolicLink == false
    else { return }

    try? FileManager.default.removeItem(at: copy)
  }
}
