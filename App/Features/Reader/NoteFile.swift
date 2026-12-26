import Core
import CoreTransferable
import Persistence
import UniformTypeIdentifiers

/// The note's original HTML file, shared byte for byte under a readable file name.
struct NoteFile: Transferable {
  let url: URL
  let filename: String

  static var transferRepresentation: some TransferRepresentation {
    // The bytes, not the file: of a file the system hands over a temporary copy, and that was
    // gone before a share extension came to read it (seen on iOS 26.5, `ShareExtensionTests`).
    DataRepresentation(exportedContentType: .html) { file in
      try Data(contentsOf: file.url, options: .mappedIfSafe)
    }
    .suggestedFileName { $0.filename }
  }
}

extension NoteSummary {
  var shareFilename: String { SharedFileName.html(originalFilename, title: title) }
  /// Without an ending.
  var shareBasename: String { SharedFileName.base(originalFilename, title: title) }
  var pdfFilename: String { SharedFileName.pdf(originalFilename, title: title) }
  var markedPDFFilename: String {
    SharedFileName.pdf(phrase: String(localized: .Reader.inkMarkedFilename(shareBasename)))
  }
}
