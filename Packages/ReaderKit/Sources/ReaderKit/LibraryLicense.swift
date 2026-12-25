import Foundation

/// The license of a library the app carries for notes (`OfflineLibraries`). They ask to be
/// shown with every copy.
public struct LibraryLicense: Identifiable, Equatable, Sendable {
  public let name: String
  /// The text, without the line breaks inside a paragraph.
  public let paragraphs: [String]

  public var id: String { name }

  /// Every carried library and where its license is.
  static let files = [
    (name: "Chart.js", file: "chartjs/LICENSE"),
    (name: "KaTeX", file: "katex/LICENSE"),
    (name: "mhchem", file: "katex/contrib/LICENSE-mhchem"),
    (name: "Tailwind CSS", file: "tailwindcss/LICENSE"),
  ]

  @concurrent
  public static func all() async -> [LibraryLicense] {
    files.compactMap { library in
      guard let url = NoteSchemeHandler.libraryURL(library.file),
        let text = try? String(contentsOf: url, encoding: .utf8)
      else { return nil }
      return LibraryLicense(name: library.name, paragraphs: paragraphs(of: text))
    }
  }

  static func paragraphs(of text: String) -> [String] {
    text.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .split(separator: "")
      .map { $0.joined(separator: " ") }
  }
}
