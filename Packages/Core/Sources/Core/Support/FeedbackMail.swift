import Foundation

/// The email a user can send us: only what is needed to repeat a problem, never a note.
/// The user sees all of it in Mail before sending.
public struct FeedbackMail: Equatable, Sendable {
  public let address: String
  public let app: String
  public let system: String
  public let device: String

  public init(address: String, app: String, system: String, device: String) {
    self.address = address
    self.app = app
    self.system = system
    self.device = device
  }

  /// A `mailto:` link with the subject and the first lines filled in. Nil without a usable
  /// address.
  public var url: URL? {
    let parts = address.split(separator: "@", omittingEmptySubsequences: false)
    guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }),
      let recipient = Self.encoded(address, alsoAllowing: "@"),
      let subject = Self.encoded(app),
      let body = Self.encoded("\r\n\r\n\r\n\(app)\r\n\(system)\r\n\(device)")
    else { return nil }
    return URL(string: "mailto:\(recipient)?subject=\(subject)&body=\(body)")
  }

  /// Strict on purpose: `+`, `&` and `?` have a meaning in the link, and app names hold them.
  private static func encoded(_ text: String, alsoAllowing extra: String = "") -> String? {
    var allowed = CharacterSet(charactersIn: "-._~" + extra)
    allowed.insert(charactersIn: "a"..."z")
    allowed.insert(charactersIn: "A"..."Z")
    allowed.insert(charactersIn: "0"..."9")
    return text.addingPercentEncoding(withAllowedCharacters: allowed)
  }
}
