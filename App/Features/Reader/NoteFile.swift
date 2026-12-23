import CoreTransferable
import Persistence
import UniformTypeIdentifiers

/// The note's original HTML file, shared byte for byte under a readable file name.
struct NoteFile: Transferable {
  let url: URL
  let filename: String

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: .html) { file in
      SentTransferredFile(file.url)
    }
    .suggestedFileName { $0.filename }
  }
}

extension NoteSummary {
  /// The received file name, or the title, or a neutral name, always ending in `.html`.
  var shareFilename: String {
    let base = originalFilename ?? (title.isEmpty ? "note" : title)
    let safe = base.map { "/:\\?%*|\"<>".contains($0) ? "-" : $0 }
    let name = String(safe).trimmingCharacters(in: .whitespacesAndNewlines)
    let lowered = name.lowercased()
    return lowered.hasSuffix(".html") || lowered.hasSuffix(".htm") ? name : name + ".html"
  }
}
