import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

@MainActor
@Suite("Sample note")
struct SampleNoteTests {
  @Test("Exploring the sample again, even twice at once, opens one sample note")
  func sampleIsNotDuplicated() async throws {
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory(), router: router)

    await model.importSample()
    async let first: Void = model.importSample()
    async let second: Void = model.importSample()
    _ = await (first, second)

    #expect(router.presentedError == nil)
    #expect(model.notes.count == 1)
    #expect(model.notes.first?.source == .sample)
    #expect(router.selectedNoteID == LibraryModel.sampleDeliveryID)
  }

  @Test("A deleted sample can be explored again")
  func deletedSampleComesBack() async throws {
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory(), router: router)

    await model.importSample()
    await model.delete(LibraryModel.sampleDeliveryID)
    #expect(model.notes.isEmpty)

    await model.importSample()
    #expect(model.notes.count == 1)
  }
}
