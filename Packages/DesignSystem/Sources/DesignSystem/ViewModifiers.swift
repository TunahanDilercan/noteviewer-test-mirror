import SwiftUI

extension View {
  /// Limits our own text layouts to a comfortable reading width and centers them.
  ///
  /// Only for app UI and our templates. External HTML in the reader always gets the full
  /// width the window allows (docs/13 §3.1 rule 2).
  public func readableContentWidth() -> some View {
    frame(maxWidth: Metrics.readableWidth)
      .frame(maxWidth: .infinity)
  }
}
