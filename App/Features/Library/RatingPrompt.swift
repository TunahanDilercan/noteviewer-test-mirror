import Core
import Foundation
import StoreKit
import SwiftUI

/// Asks for a rating back in the library, after a note with the user's own writing
/// (`RatingRule`). Only the system's own window is used, without asking first whether
/// someone is happy.
struct RatingPrompt: ViewModifier {
  private static let key = "ratingRule"
  @Environment(\.requestReview) private var requestReview
  let router: AppRouter
  let model: LibraryModel
  let dependencies: AppDependencies

  func body(content: Content) -> some View {
    content.onChange(of: router.selectedNoteID) { left, opened in
      // On iPad notes follow each other without the library in between.
      guard let left, opened != left, left != model.deletingID, !UITestSupport.isInMemory
      else { return }
      leftNote(left)
    }
  }

  private func leftNote(_ id: UUID) {
    guard let session = dependencies.openInkSession(for: id), session.lastWrittenPage != nil
    else { return }
    var rule = Self.stored
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    let hasProblem =
      session.saveState == .failed || session.saveState == .conflict
      || router.presentedError != nil
    let asks = rule.leftWrittenNote(version: version, hasProblem: hasProblem)
    Self.stored = rule
    guard asks else { return }
    Task {
      // Once the screen is calm, and never over something else.
      try? await Task.sleep(for: .seconds(1))
      guard !router.isPresenting, Self.stored.askedVersion != version else { return }
      Self.stored.asked(version: version)
      requestReview()
    }
  }

  private static var stored: RatingRule {
    get {
      UserDefaults.standard.data(forKey: key)
        .flatMap { try? JSONDecoder().decode(RatingRule.self, from: $0) } ?? RatingRule()
    }
    set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
  }
}
