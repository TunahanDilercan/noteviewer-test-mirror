import Core
import SwiftUI

@main
struct HTMLAIViewerApp: App {
  /// The library, shared by all windows. UI tests use throwaway storage but the build's
  /// real Pro setting, so Pro gating is exercised exactly as users see it.
  @State private var opener = LibraryOpener { try AppDependencies.open() }

  var body: some Scene {
    WindowGroup {
      LibraryRootView(opener: opener)
    }
  }
}
