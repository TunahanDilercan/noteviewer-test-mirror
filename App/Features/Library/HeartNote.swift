import Core
import Foundation

/// The 3D heart the app brings along: its pictures once, its words once for each language
/// (written by samples/heart/app_files.py). Languages without words show the English ones.
enum HeartNote {
  @concurrent
  static func page(in language: String) async -> Data? {
    guard let words = words(in: language) ?? words(in: "en"),
      let url = Bundle.main.url(forResource: "heart-note", withExtension: "html"),
      let template = try? String(contentsOf: url, encoding: .utf8)
    else { return nil }
    return NoteTemplate.filled(template, with: words).map { Data($0.utf8) }
  }

  private static func words(in language: String) -> [String: String]? {
    guard let url = Bundle.main.url(forResource: "heart-note-\(language)", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return nil }
    return try? JSONDecoder().decode([String: String].self, from: data)
  }
}
