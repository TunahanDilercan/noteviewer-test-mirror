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

  @Test("A poster's size is checked again outside the page")
  func posterSizes() {
    #expect(PosterPage.size([3000, 4000]) == CGSize(width: 3000, height: 4000))
    #expect(PosterPage.size([1000, 1]) == CGSize(width: 1000, height: 1))
    for sides in [
      [], [3000], [999, 4000], [3000, 0], [3000, -1], [3000, 14_001], [20_000, 100],
      [.infinity, 100], [.nan, 100], [3000, 4000, 1],
    ] as [[Double]] {
      #expect(PosterPage.size(sides) == nil, "\(sides)")
    }
  }
}
