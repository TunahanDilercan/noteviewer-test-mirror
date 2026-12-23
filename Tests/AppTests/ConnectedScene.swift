import UIKit

extension UIWindowScene {
  /// The host app's scene, for tests that need a real window.
  @MainActor static var connected: UIWindowScene? {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
  }
}
