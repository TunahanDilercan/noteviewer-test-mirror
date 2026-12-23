import SwiftUI
import UIKit

extension View {
  /// Presents a `UserFacingError` as an alert with its recovery action.
  func userFacingErrorAlert(_ error: Binding<PresentedError?>) -> some View {
    modifier(UserFacingErrorAlert(error: error))
  }
}

private struct UserFacingErrorAlert: ViewModifier {
  @Binding var error: PresentedError?

  func body(content: Content) -> some View {
    content.alert(
      error.map { Text($0.error.title) } ?? Text(verbatim: ""),
      isPresented: Binding(
        get: { error != nil },
        set: { isPresented in if !isPresented { error = nil } }
      ),
      presenting: error
    ) { presented in
      switch presented.error.recovery {
      case .copyAIPrompt:
        Button {
          UIPasteboard.general.string = String(localized: .Import.aiPrompt)
        } label: {
          Text(presented.error.recovery.title)
        }
        Button(role: .cancel) {
        } label: {
          Text(.Errors.okAction)
        }
      case .tryAgain, .dismiss:
        Button(role: .cancel) {
        } label: {
          Text(presented.error.recovery.title)
        }
      }
    } message: { presented in
      Text(presented.error.message)
    }
  }
}
