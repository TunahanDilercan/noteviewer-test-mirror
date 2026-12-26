import SwiftUI

/// Sends the original note on. Shows the app's icon beside the title: without one the system
/// draws an empty grid.
struct NoteShareLink: View {
  let file: NoteFile
  let title: String

  var body: some View {
    ShareLink(item: file, preview: SharePreview(title, icon: Image(.shareIcon))) {
      Label {
        Text(.Reader.share)
      } icon: {
        Image(systemName: "square.and.arrow.up")
      }
    }
  }
}
