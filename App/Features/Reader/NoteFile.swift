import Core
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
  var shareFilename: String { SharedFileName.html(originalFilename, title: title) }
  /// Without an ending.
  var shareBasename: String { SharedFileName.base(originalFilename, title: title) }
  var pdfFilename: String { SharedFileName.pdf(originalFilename, title: title) }
}
