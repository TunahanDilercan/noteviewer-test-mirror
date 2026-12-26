import Foundation
import Testing

/// The sample note of one language, as it is in the app.
struct SampleNote {
  let html: String
  private let json: String

  static let languages: [String] =
    (Bundle.main.urls(forResourcesWithExtension: "html", subdirectory: nil) ?? [])
    .map { $0.deletingPathExtension().lastPathComponent }
    .filter { $0.hasPrefix("sample-note-") }
    .map { String($0.dropFirst("sample-note-".count)) }
    .sorted()

  init(language: String) throws {
    let url = try #require(
      Bundle.main.url(forResource: "sample-note-\(language)", withExtension: "html"))
    html = try String(contentsOf: url, encoding: .utf8)
    json = String(try #require(html.firstMatch(of: /var QUESTIONS = (.+);\n/)).1)
  }

  /// Headings, paragraphs, questions and options.
  var texts: [String] {
    get throws {
      html.matches(of: /<h2[^>]*>(.+?)<\/h2>/).map { String($0.1) }
        + html.matches(of: /<h2>.+?<\/h2>\s*<p>(.+?)<\/p>/).map { String($0.1) }
        + (try questions()).flatMap { [$0.text] + $0.options }
    }
  }

  /// Marks that belong on one page: a heading and its text, a question and its answers.
  let marks: [[String]] =
    (1...3).map { ["HEADING\(letter($0))", "TEXT\(letter($0))"] } + [["QUIZ", "QUESTIONA"]]
    + (1...3).map { question in
      ["QUESTION\(letter(question))"]
        + (1...3).map { "OPTION\(letter(question))\(letter($0))" }
    }

  /// The same page with a mark after each text.
  func marked() throws -> String {
    var section = 0
    var marked = html.replacing(/<h2>(.+?)<\/h2>(\s*)<p>(.+?)<\/p>/) { match in
      section += 1
      let mark = Self.letter(section)
      return "<h2>\(match.1) HEADING\(mark)</h2>\(match.2)<p>\(match.3) TEXT\(mark)</p>"
    }
    marked.replace(/<h2 id="quiz">(.+?)<\/h2>/) { "<h2 id=\"quiz\">\($0.1) QUIZ</h2>" }
    try #require(section == 3)

    var all = try rawQuestions()
    for index in all.indices {
      let mark = Self.letter(index + 1)
      all[index]["q"] = "\(all[index]["q"] ?? "") QUESTION\(mark)"
      let options = all[index]["options"] as? [String] ?? []
      all[index]["options"] = options.enumerated().map {
        "\($0.element) OPTION\(mark)\(Self.letter($0.offset + 1))"
      }
    }
    let data = try JSONSerialization.data(withJSONObject: all)
    return marked.replacing(json, with: String(decoding: data, as: UTF8.self))
  }

  /// The same page after every question was answered.
  func solved(wrongly: Bool) -> String {
    let answers = """
      <script>
        var given = {};
        load = function () { return given; };
        save = function (answers) { given = answers; };
        QUESTIONS.forEach(function (question, index) {
          given[index] = (question.answer + \(wrongly ? 1 : 0)) % question.options.length;
        });
        render();
      </script>
      """
    return html.replacing("</body>", with: answers + "</body>")
  }

  private func questions() throws -> [(text: String, options: [String])] {
    try rawQuestions().map {
      (try #require($0["q"] as? String), try #require($0["options"] as? [String]))
    }
  }

  private func rawQuestions() throws -> [[String: Any]] {
    let object = try JSONSerialization.jsonObject(with: Data(json.utf8))
    return try #require(object as? [[String: Any]])
  }

  /// 1 is A. Letters, because a page also has numbers of its own.
  private static func letter(_ number: Int) -> String {
    String(UnicodeScalar(UInt8(64 + number)))
  }
}
