import Core
import Foundation
import Testing

@testable import HTMLAIViewer

@Suite("UserFacingError")
struct UserFacingErrorTests {
  private func english(_ resource: LocalizedStringResource) -> String {
    var resource = resource
    resource.locale = Locale(identifier: "en")
    return String(localized: resource)
  }

  @Test("Empty input maps to the empty-file message")
  func emptyInput() {
    let error = UserFacingError(CoreError.emptyInput)
    #expect(english(error.title) == "This file is empty")
    #expect(error.recovery == .dismiss)
  }

  @Test(
    "Non-HTML content gives a specific hint and offers the AI prompt",
    arguments: [
      (ContentKind.jsxSource, "React"),
      (.htmlFragment, "part of a page"),
      (.markdown, "Markdown"),
      (.plainText, "No HTML page"),
    ]
  )
  func hints(kind: ContentKind, expectedFragment: String) {
    let error = UserFacingError(CoreError.notHTMLDocument(kind: kind))
    #expect(english(error.title) == "This isn’t a web page")
    #expect(english(error.message).contains(expectedFragment))
    #expect(error.recovery == .copyAIPrompt)
    #expect(english(error.recovery.title) == "Copy AI Prompt")
  }

  @Test("Too-large files show both sizes")
  func tooLarge() {
    let error = UserFacingError(CoreError.tooLarge(byteCount: 12_000_000, limit: 8_000_000))
    let message = english(error.message)
    #expect(message.hasPrefix("Files up to "))
    #expect(message.contains("8"))
    #expect(message.contains("12"))
  }

  @Test("Errors table resolves in another language")
  func turkish() {
    var resource = UserFacingError(CoreError.emptyInput).title
    resource.locale = Locale(identifier: "tr")
    #expect(String(localized: resource) == "Bu dosya boş")
  }
}
