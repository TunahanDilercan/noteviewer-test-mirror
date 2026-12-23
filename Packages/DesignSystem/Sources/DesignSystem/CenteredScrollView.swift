import SwiftUI

/// Centers its content vertically when it fits and scrolls when it does not.
///
/// Use it for empty states and messages: in a fixed overlay, large Dynamic Type sizes
/// and long translations get clipped (found by the accessibility audit in K7).
public struct CenteredScrollView<Content: View>: View {
  private let content: Content

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  public var body: some View {
    GeometryReader { proxy in
      ScrollView {
        content
          .frame(maxWidth: .infinity, minHeight: proxy.size.height)
      }
    }
  }
}
