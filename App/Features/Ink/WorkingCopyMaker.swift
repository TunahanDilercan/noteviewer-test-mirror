import Core
import PDFKit
import Persistence
import ReaderKit
import os

extension InkSession {
  /// Lays the live page out on paper as the note's working copy. An existing copy is
  /// reused, so earlier ink stays on the same diagram.
  /// - Returns: whether there is a working copy to write on.
  func prepareWorkingCopy(from reader: ReaderController, isPageLoaded: Bool) async -> Bool {
    guard workingCopy == nil else { return true }
    guard isPageLoaded, !reader.isLoading, let pdf = await reader.pagedPDF(),
      let document = PDFDocument(data: pdf), let first = document.page(at: 0)
    else { return false }
    let size = first.bounds(for: .mediaBox).size
    do {
      try await createWorkingCopy(
        document: pdf, pageCount: document.pageCount,
        pageSize: InkSize(width: size.width, height: size.height))
      return true
    } catch {
      Logger.app.error("Working copy failed: \(error.logCode, privacy: .public)")
      return false
    }
  }
}
