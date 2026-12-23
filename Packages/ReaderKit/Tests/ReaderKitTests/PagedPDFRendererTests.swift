import Foundation
import Testing

@testable import ReaderKit

@Suite("Paged PDF")
@MainActor
struct PagedPDFRendererTests {
  @Test("Zero drawn pages is a failure even though PDF bytes exist")
  func zeroPagesFails() {
    let headerOnly = Data("%PDF-1.3\n%%EOF".utf8)
    #expect(PagedPDFRenderer.accept(headerOnly, pageCount: 0) == nil)
    #expect(PagedPDFRenderer.accept(Data(), pageCount: 3) == nil)
    #expect(PagedPDFRenderer.accept(headerOnly, pageCount: 1) == headerOnly)
  }
}
