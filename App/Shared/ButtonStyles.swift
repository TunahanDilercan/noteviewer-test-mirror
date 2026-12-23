import SwiftUI

extension View {
  /// The one main action of a screen. Uses its own fill color: the accent color that is
  /// light enough to read as text in Dark Mode is too light behind white text.
  func mainActionStyle() -> some View {
    buttonStyle(.borderedProminent).tint(Color(.accentFill))
  }
}
