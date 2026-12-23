import SwiftUI

/// What Pro adds. The Pro screen names the one the user just reached for first.
enum ProFeature: String, CaseIterable, Identifiable {
  case pdfExport
  case folders

  var id: Self { self }

  var title: LocalizedStringResource {
    switch self {
    case .pdfExport: .Store.pdfFeature
    case .folders: .Store.foldersFeature
    }
  }

  var symbol: String {
    switch self {
    case .pdfExport: "doc.richtext"
    case .folders: "folder"
    }
  }

  /// All features, the wanted one first.
  static func listed(startingWith wanted: ProFeature?) -> [ProFeature] {
    guard let wanted else { return allCases }
    return [wanted] + allCases.filter { $0 != wanted }
  }
}
