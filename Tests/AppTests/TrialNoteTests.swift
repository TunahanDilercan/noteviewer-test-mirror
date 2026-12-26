import Foundation
import Persistence
import Testing

@testable import HTMLAIViewer

/// The tests run on a debug build, which carries the notes for testers. That the store build
/// does not is checked on the Release build (`ReviewPathTests`).
@MainActor
@Suite("Trial notes")
struct TrialNoteTests {
  @Test("Nine notes, in order, each with its title")
  func areListed() async {
    let notes = await TrialNote.all()
    #expect(notes.map(\.id) == Array(2...10))
    #expect(notes.dropFirst().first?.title == "Türev: Teğetin Eğimi")
    #expect(Set(notes.map(\.deliveryID)).count == notes.count)
  }

  @Test("Each opens as a note with that title, once")
  func eachOpensOnce() async {
    let router = AppRouter()
    let model = LibraryModel(dependencies: .inMemory(), router: router)
    let trials = await TrialNote.all()

    for trial in trials + trials {
      await model.importTrial(trial)
      #expect(router.selectedNoteID == trial.deliveryID)
    }

    #expect(router.presentedError == nil)
    #expect(model.notes.count == trials.count)
    #expect(Set(model.notes.map(\.title)) == Set(trials.map(\.title)))
  }

  @Test(
    "Other pages of the app are not taken for one",
    arguments: ["sample-note-en", "heart-note", "LICENSE"])
  func otherFiles(name: String) {
    let url = URL(filePath: "/tmp/\(name).html")
    #expect(TrialNote(file: url) == nil)
  }
}
