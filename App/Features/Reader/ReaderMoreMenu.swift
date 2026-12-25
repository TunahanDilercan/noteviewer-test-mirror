import Persistence
import SwiftUI

/// The reader's More menu: what the library offers for the note and, for the interactive
/// page, zoom, find, PDF export and resetting quiz answers.
struct ReaderMoreMenu: View {
  private static let zoomRange = NoteSummary.pageZoomRange
  private static let zoomStep = 0.1

  /// The note's name, where the bar has no room for it.
  let title: String?
  let isWriting: Bool
  /// Share with Handwriting, where the bar has no room for it.
  let shareMarked: (() -> Void)?
  @Binding var pageZoom: Double
  /// Pro unlocked: PDF export runs; otherwise the menu shows a lock and opens Pro.
  let canExportPDF: Bool
  let isFavorite: Bool
  let actions: ReaderNoteActions
  let reminder: ReviewReminderMenu
  let find: () -> Void
  let exportPDF: () -> Void
  let resetAnswers: () -> Void
  @State private var isConfirmingReset = false

  var body: some View {
    Menu {
      Section {
        if let shareMarked { ShareMarkedButton(action: shareMarked) }
        FavoriteButton(isFavorite: isFavorite, action: actions.toggleFavorite)
        RenameNoteButton(action: actions.rename)
        MoveToFolderButton(action: actions.move)
        reminder
      } header: {
        if let title { Text(verbatim: title) }
      }
      Section {
        Button(action: actions.makeQuiz) {
          Label {
            Text(.Import.quizTitle)
          } icon: {
            Image(systemName: "checklist")
          }
        }
        .accessibilityIdentifier("reader.makeQuiz")
      }
      if !isWriting { pageActions }
      DeleteNoteButton(action: actions.delete)
        .accessibilityIdentifier("reader.delete")
    } label: {
      Label {
        Text(.Reader.more)
      } icon: {
        Image(systemName: "ellipsis")
      }
    }
    .accessibilityIdentifier("reader.more")
    // On the button, not on the page: the question then opens from where it was asked.
    .confirmationDialog(
      Text(.Reader.resetConfirmTitle), isPresented: $isConfirmingReset,
      titleVisibility: .visible
    ) {
      Button(role: .destructive, action: resetAnswers) {
        Text(.Reader.resetAction)
      }
    } message: {
      Text(.Reader.resetConfirmMessage)
    }
  }

  @ViewBuilder
  private var pageActions: some View {
    ControlGroup { zoomButtons }
      .controlGroupStyle(.compactMenu)
    Section {
      Button {
        find()
      } label: {
        Label {
          Text(.Reader.find)
        } icon: {
          Image(systemName: "magnifyingglass")
        }
      }
      .keyboardShortcut("f", modifiers: .command)
      Button {
        exportPDF()
      } label: {
        Label {
          Text(.Reader.exportPDF)
        } icon: {
          Image(systemName: canExportPDF ? "doc.richtext" : "lock")
        }
      }
      .keyboardShortcut("p", modifiers: .command)
      .accessibilityIdentifier("reader.exportPDF")
    }
    Button(role: .destructive) {
      isConfirmingReset = true
    } label: {
      Label {
        Text(.Reader.resetAnswers)
      } icon: {
        Image(systemName: "arrow.counterclockwise")
      }
    }
    .accessibilityIdentifier("reader.reset")
  }

  @ViewBuilder
  private var zoomButtons: some View {
    Button {
      pageZoom = min(pageZoom + Self.zoomStep, Self.zoomRange.upperBound)
    } label: {
      Label {
        Text(.Reader.zoomIn)
      } icon: {
        Image(systemName: "plus.magnifyingglass")
      }
    }
    .keyboardShortcut("+", modifiers: .command)
    Button {
      pageZoom = max(pageZoom - Self.zoomStep, Self.zoomRange.lowerBound)
    } label: {
      Label {
        Text(.Reader.zoomOut)
      } icon: {
        Image(systemName: "minus.magnifyingglass")
      }
    }
    .keyboardShortcut("-", modifiers: .command)
    Button {
      pageZoom = 1
    } label: {
      Label {
        Text(.Reader.actualSize)
      } icon: {
        Image(systemName: "1.magnifyingglass")
      }
    }
    .keyboardShortcut("0", modifiers: .command)
  }
}
