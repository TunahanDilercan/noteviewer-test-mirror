import Testing

@testable import Core

@Suite("Note template")
struct NoteTemplateTests {
  @Test("Every place gets its words, also twice, side by side and at both ends")
  func fillsEveryPlace() {
    let page = NoteTemplate.filled("{{a}}<b>{{a}}{{b}}</b>{{b}}", with: ["a": "Kalp", "b": "قلب"])
    #expect(page == "Kalp<b>Kalpقلب</b>قلب")
  }

  @Test("Words that look like a place or hold braces are left as they are")
  func wordsAreNotFilledAgain() {
    let words = ["a": "{{b}}", "b": #"{"x":{"y":1}}"#]
    #expect(
      NoteTemplate.filled("{{a}}|{{b}}|f(){if(x){y}}", with: words)
        == #"{{b}}|{"x":{"y":1}}|f(){if(x){y}}"#)
  }

  @Test(
    "A place without words or without an end gives no page",
    arguments: ["{{missing}}", "<p>{{a</p>", "{{a}}{{"])
  func holesAreRefused(template: String) {
    #expect(NoteTemplate.filled(template, with: ["a": "x"]) == nil)
  }

  @Test("A page without places stays the same")
  func plainPage() {
    #expect(NoteTemplate.filled("<p>{ }</p>", with: [:]) == "<p>{ }</p>")
    #expect(NoteTemplate.filled("", with: [:])?.isEmpty == true)
  }
}
