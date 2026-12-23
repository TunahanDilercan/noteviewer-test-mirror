import Foundation
import Testing

@testable import ReaderKit

@Suite("Load failures")
struct LoadFailureTests {
  @Test("A stopped load is not a failure; a file that cannot be read is")
  func cancellation() {
    #expect(ReaderCoordinator.isCancellation(URLError(.cancelled)))
    #expect(!ReaderCoordinator.isCancellation(URLError(.cannotOpenFile)))
    // Same number, another domain.
    #expect(!ReaderCoordinator.isCancellation(NSError(domain: "Other", code: -999)))
  }
}
