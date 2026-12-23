/// Errors produced by Core.
///
/// Core never shows text to the user. The app layer maps each case to a localized
/// `UserFacingError` with a recovery action (docs/13 §7).
public enum CoreError: Error, Equatable, Sendable {
  /// The input was empty or contained only whitespace.
  case emptyInput
  /// The input is not a full HTML document. `kind` says what it looks like instead,
  /// so the app can suggest the right fix (for example "ask the AI for a single HTML file").
  case notHTMLDocument(kind: ContentKind)
  /// The bytes could not be decoded as text.
  case undecodable
  /// The input is larger than the allowed limit.
  case tooLarge(byteCount: Int, limit: Int)
}
