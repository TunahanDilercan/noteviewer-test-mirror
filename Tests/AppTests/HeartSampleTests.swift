import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

/// The heart the app brings along, put together from its pictures and the words of a language.
@MainActor
@Suite("Heart sample")
struct HeartSampleTests {
  private static let languages: [String] =
    (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
    .map { $0.deletingPathExtension().lastPathComponent }
    .filter { $0.hasPrefix("heart-note-") }
    .map { String($0.dropFirst("heart-note-".count)) }
    .sorted()

  @Test("The Turkish heart is the showcase note, byte for byte")
  func isTheShowcaseNote() async throws {
    let url = try #require(
      Bundle(for: TestBundle.self).url(forResource: "11-kalp-3b", withExtension: "html"))
    let page = try #require(await HeartNote.page(in: "tr"))
    #expect(page == (try Data(contentsOf: url)))
  }

  @Test("Every language with words gives a whole page in that language")
  func everyLanguage() async throws {
    #expect(Self.languages.count >= 47)
    for language in Self.languages {
      let page = try #require(await HeartNote.page(in: language), "\(language)")
      let start = String(decoding: page.prefix(400), as: UTF8.self)
      #expect(start.contains("lang=\"\(language)\""), "\(language)")
    }
  }

  @Test("A language without words shows the English heart")
  func englishInstead() async {
    #expect(await HeartNote.page(in: "xx") == HeartNote.page(in: "en"))
  }

  @Test("Opened twice it is one note, and the sample note stays beside it")
  func isNotDuplicated() async {
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory(), router: router)

    await model.importSample()
    await model.importHeart()
    await model.importHeart()

    #expect(router.presentedError == nil)
    #expect(model.notes.count == 2)
    #expect(router.selectedNoteID == LibraryModel.heartDeliveryID)
  }
}

private final class TestBundle {}
