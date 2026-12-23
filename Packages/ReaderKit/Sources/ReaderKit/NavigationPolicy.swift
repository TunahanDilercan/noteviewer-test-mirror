import Foundation

/// The reader's navigation rules (docs/13 §8 red line 3). Pure, so it is unit-tested.
///
/// A note may only navigate within its own `note://<id>/` origin. Outside links never get
/// here as a user's wish: WebKit reports a script's click like a tap (`.linkActivated`),
/// so the only way out is the request `ClickGuard` makes for a real tap.
public struct NavigationPolicy: Sendable {
  public static let scheme = "note"
  static let externalSchemes: Set<String> = ["http", "https", "mailto", "tel", "sms"]

  public let noteID: UUID

  public init(noteID: UUID) {
    self.noteID = noteID
  }

  /// The URL the reader loads for a note.
  public static func url(for noteID: UUID) -> URL {
    var components = URLComponents()
    components.scheme = scheme
    components.host = noteID.uuidString.lowercased()
    components.path = "/index.html"
    return components.url ?? URL(fileURLWithPath: "/")
  }

  /// True for the note itself, in-page anchors and `about:blank`; everything else is
  /// silently refused (outside pages, `data:`, `javascript:`, `file:`…).
  public func allows(_ url: URL?) -> Bool {
    guard let url, let scheme = url.scheme?.lowercased() else { return false }
    if scheme == Self.scheme {
      return url.host()?.lowercased() == noteID.uuidString.lowercased()
    }
    return scheme == "about" && url.absoluteString.lowercased().hasPrefix("about:blank")
  }
}
