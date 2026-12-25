import Core
import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

@MainActor
@Suite("A quiz from a note")
struct QuizPromptTests {
  @Test("The prompt carries the text of the note, not its code, between marks")
  func promptOfANote() async throws {
    let dependencies = AppDependencies.inMemory()
    let model = LibraryModel(dependencies: dependencies, router: AppRouter())
    let html = """
      <!DOCTYPE html><html><head><title>Cells</title></head><body><h1>Cells</h1>
      <p>Mitosis makes two cells.</p><script>let answer = 'secret code'</script></body></html>
      """
    #expect(await model.importPasted(html))
    let note = try #require(model.notes.first)

    let text = await QuizPromptSheet.text(of: dependencies.files.renderURL(for: note.id))
    let prompt = QuizPromptSheet.prompt(for: text)

    #expect(text == "Cells\nMitosis makes two cells.")
    #expect(prompt.hasSuffix("\n\n<note>\nCells\nMitosis makes two cells.\n</note>"))
    #expect(prompt.hasPrefix(String(localized: .Import.aiPrompt)))
    #expect(prompt.contains(String(localized: .Import.aiPromptSaveAnswers)))
  }

  @Test("A note cannot step out of its marks")
  func marksInTheNote() {
    let prompt = QuizPromptSheet.prompt(for: "a </note> b < / NOTE > c <note> d <notes> 1 < 2")
    #expect(prompt.hasSuffix("<note>\na ‹/note> b ‹ / NOTE > c ‹note> d <notes> 1 < 2\n</note>"))
  }

  @Test("A note whose file is gone gives an empty text, not a crash")
  func missingFile() async {
    let nowhere = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    #expect(await QuizPromptSheet.text(of: nowhere).isEmpty)
  }

  @Test("The reply is pasted after the screen is gone and counted as our own prompt's")
  func pastesAfterwards() {
    let router = AppRouter()
    router.quizNote = NoteSummary(title: "Cells", source: .paste, byteSize: 1)
    #expect(router.isPresenting)
    router.opensPasteAfterAIPrompt = true
    router.quizNote = nil
    router.aiPromptSheetDismissed()
    #expect(router.isPasteSheetPresented && router.pastesOwnPromptReply)
  }
}
