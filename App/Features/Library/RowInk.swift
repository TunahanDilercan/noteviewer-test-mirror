import SwiftUI

/// The colour of a text or badge in a list row. With a keyboard attached, an iPad fills the
/// selected row with the accent colour: black text on the dark green, and white on the light
/// green of dark mode, could not be read.
struct RowInk: ShapeStyle {
  private let usual: AnyShapeStyle

  init(_ usual: some ShapeStyle) {
    self.usual = AnyShapeStyle(usual)
  }

  func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
    guard environment.backgroundProminence == .increased else { return usual }
    return AnyShapeStyle(environment.colorScheme == .dark ? Color.black : Color.white)
  }
}
