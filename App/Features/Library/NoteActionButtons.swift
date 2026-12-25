import SwiftUI

// What can be done with a note, the same in the library row's menu and swipes and in the
// open note's More menu.

struct FavoriteButton: View {
  let isFavorite: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label {
        isFavorite ? Text(.Library.unfavorite) : Text(.Library.favorite)
      } icon: {
        Image(systemName: isFavorite ? "star.slash" : "star")
      }
    }
  }
}

struct RenameNoteButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label {
        Text(.Library.rename)
      } icon: {
        Image(systemName: "pencil")
      }
    }
    .accessibilityIdentifier("note.rename")
  }
}

struct MoveToFolderButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label {
        Text(.Library.moveToFolder)
      } icon: {
        Image(systemName: "folder")
      }
    }
  }
}

struct DeleteNoteButton: View {
  var role: ButtonRole? = .destructive
  let action: () -> Void

  var body: some View {
    Button(role: role, action: action) {
      Label {
        Text(.Library.delete)
      } icon: {
        Image(systemName: "trash")
      }
    }
  }
}

/// iPad: two notes side by side, or the same note twice.
struct OpenInNewWindowButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label {
        Text(.Library.openInNewWindow)
      } icon: {
        Image(systemName: "macwindow.badge.plus")
      }
    }
    .accessibilityIdentifier("library.openInNewWindow")
  }
}
