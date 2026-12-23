import SwiftUI

extension View {
  /// Why a chat link does not open here, and the two ways that work. Attached to the whole
  /// window: on iPad the button is beside the library, which can be hidden.
  func linkHelpAlert(isPresented: Binding<Bool>, router: AppRouter) -> some View {
    alert(Text(.Library.linkHelp), isPresented: isPresented) {
      Button {
        router.isFileImporterPresented = true
      } label: {
        Text(.Library.openFile)
      }
      Button {
        router.isPasteSheetPresented = true
      } label: {
        Text(.Library.pasteHTML)
      }
      Button(role: .cancel) {
      } label: {
        Text(.Import.cancelAction)
      }
    } message: {
      Text(.Library.linkHelpMessage)
    }
  }
}
