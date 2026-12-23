/// What a note may load. The default is fully offline (docs/09 §5.4, docs/07).
///
/// Inline scripts and styles always run: they are the note itself. `'unsafe-eval'` is
/// allowed because with the network closed it adds no capability beyond inline scripts,
/// and some libraries (Alpine, Vue templates, Tailwind Play) need it.
public struct SandboxPolicy: Equatable, Sendable {
  /// Schemes the app serves from itself (`note://` pages, bundled libraries).
  public var localSchemes: [String]
  /// Remote origins the user allowed for this note, e.g. `https://cdn.jsdelivr.net`.
  /// Only scripts, styles and fonts may come from them; never fetch, images or frames.
  public var allowedLibraryOrigins: [String]

  public init(localSchemes: [String], allowedLibraryOrigins: [String] = []) {
    self.localSchemes = localSchemes
    self.allowedLibraryOrigins = allowedLibraryOrigins
  }

  /// No network at all. Resources only from the app's own `note:` scheme.
  public static let offline = SandboxPolicy(localSchemes: ["note"])

  /// The Content-Security-Policy injected into every note.
  public var contentSecurityPolicy: String {
    let local = localSchemes.map { "\($0):" }
    let libraries = allowedLibraryOrigins
    let directives: [[String]] = [
      ["default-src", "'none'"],
      ["script-src", "'unsafe-inline'", "'unsafe-eval'"] + local + libraries,
      ["style-src", "'unsafe-inline'"] + local + libraries,
      ["font-src", "data:"] + local + libraries,
      ["img-src", "data:", "blob:"] + local,
      ["media-src", "data:", "blob:"] + local,
      ["connect-src", "'none'"],
      ["form-action", "'none'"],
      ["frame-src", "'none'"],
      ["worker-src", "'none'"],
      ["object-src", "'none'"],
      ["base-uri", "'none'"],
    ]
    return directives.map { $0.joined(separator: " ") }.joined(separator: "; ")
  }
}
