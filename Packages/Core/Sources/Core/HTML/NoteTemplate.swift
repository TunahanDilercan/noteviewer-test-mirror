import Foundation

/// A page the app brings along with places like `{{title}}` for the words of one language.
public enum NoteTemplate {
  /// The finished page, or nil when a place has no words: a page with holes is never shown.
  /// Words are put in as they are; text that looks like a place stays text.
  public static func filled(_ template: String, with words: [String: String]) -> String? {
    var pieces = template.components(separatedBy: "{{")
    var page = pieces.removeFirst()
    for piece in pieces {
      guard let end = piece.range(of: "}}"), let word = words[String(piece[..<end.lowerBound])]
      else { return nil }
      page += word
      page += piece[end.upperBound...]
    }
    return page
  }
}
