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
      // A copy of ours, handed over as it is. The system's own temporary copy was gone
      // before a share extension came to read it, and it was called "original.html".
      SentTransferredFile(try file.copy(), allowAccessingOriginalFile: true)
    }
    .suggestedFileName { $0.filename }
  }

  /// Goes with the exports of this launch (`PDFExportLocation.removeOld`).
  private func copy() throws -> URL {
    let copy = try PDFExportLocation.makeURL(filename: filename)
    try FileManager.default.copyItem(at: url, to: copy)
    return copy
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
