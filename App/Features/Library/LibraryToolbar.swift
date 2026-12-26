import Core
import SwiftUI

/// The library's buttons. Compact width: filter, search and Add sit at the bottom, where
/// a thumb reaches them, as in Mail and Notes. Regular width: above the sidebar.
struct LibraryToolbar: ToolbarContent {
  let router: AppRouter
  @Bindable var model: LibraryModel
  let isCompact: Bool
  let offersPro: Bool
  @Binding var isLinkHelpPresented: Bool

  var body: some ToolbarContent {
    if isCompact {
      ToolbarItem(placement: .primaryAction) { moreMenu }
      if model.notes.isEmpty {
        ToolbarSpacer(.flexible, placement: .bottomBar)
      } else {
        ToolbarItem(placement: .bottomBar) { LibraryFilterMenu(model: model) }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        DefaultToolbarItem(kind: .search, placement: .bottomBar)
        ToolbarSpacer(.flexible, placement: .bottomBar)
      }
      ToolbarItem(placement: .bottomBar) { addMenu }
    } else {
      ToolbarItemGroup(placement: .primaryAction) {
        if !model.notes.isEmpty { LibraryFilterMenu(model: model) }
        moreMenu
        addMenu
      }
    }
  }

  private var addMenu: some View {
    Menu {
      Button {
        router.isFileImporterPresented = true
      } label: {
        Label {
          Text(.Library.openFile)
        } icon: {
          Image(systemName: "folder")
        }
      }
      .keyboardShortcut("o", modifiers: .command)
      .accessibilityIdentifier("library.menuOpenNote")
      Button {
        router.isPasteSheetPresented = true
      } label: {
        Label {
          Text(.Library.pasteHTML)
        } icon: {
          Image(systemName: "doc.on.clipboard")
        }
      }
      .keyboardShortcut("v", modifiers: [.command, .shift])
      Button {
        router.isAIPromptSheetPresented = true
      } label: {
        Label {
          Text(.Import.aiPromptTitle)
        } icon: {
          Image(systemName: "text.bubble")
        }
      }
      .accessibilityIdentifier("library.menuAIPrompt")
      Divider()
      Button {
        Task { await model.importSample() }
      } label: {
        Label {
          Text(.Library.trySample)
        } icon: {
          Image(systemName: "sparkles")
        }
      }
      .accessibilityIdentifier("library.menuSample")
      Button {
        Task { await model.importHeart() }
      } label: {
        Label {
          Text(.Library.heartSample)
        } icon: {
          Image(systemName: "heart")
        }
      }
      .accessibilityIdentifier("library.menuHeart")
      if !model.trialNotes.isEmpty { trialMenu }
    } label: {
      Label {
        Text(.Library.addMenu)
      } icon: {
        Image(systemName: "plus")
      }
    }
    .accessibilityIdentifier("library.add")
  }

  private var trialMenu: some View {
    Menu {
      ForEach(model.trialNotes) { note in
        Button {
          Task { await model.importTrial(note) }
        } label: {
          Text(verbatim: note.title)
        }
      }
    } label: {
      Label {
        Text(.Library.moreSamples)
      } icon: {
        Image(systemName: "books.vertical")
      }
    }
    .accessibilityIdentifier("library.menuTrial")
  }

  private var moreMenu: some View {
    Menu {
      Button {
        isLinkHelpPresented = true
      } label: {
        Label {
          Text(.Library.linkHelp)
        } icon: {
          Image(systemName: "questionmark.circle")
        }
      }
      .accessibilityIdentifier("library.menuLinkHelp")
      Button {
        router.isBackupPresented = true
      } label: {
        Label {
          Text(.Backup.title)
        } icon: {
          Image(systemName: "externaldrive")
        }
      }
      .accessibilityIdentifier("library.menuBackup")
      Button {
        router.isSupportPresented = true
      } label: {
        Label {
          Text(.Support.title)
        } icon: {
          Image(systemName: "hand.raised")
        }
      }
      .accessibilityIdentifier("library.menuSupport")
      if offersPro {
        Button {
          router.isProSheetPresented = true
        } label: {
          Label {
            Text(.Store.proTitle)
          } icon: {
            Image(systemName: "star")
          }
        }
        .accessibilityIdentifier("library.pro")
      }
    } label: {
      Label {
        Text(.Library.moreMenu)
      } icon: {
        Image(systemName: "ellipsis")
      }
    }
    .accessibilityIdentifier("library.more")
  }
}

/// All notes, favorites or one folder.
struct LibraryFilterMenu: View {
  @Bindable var model: LibraryModel

  var body: some View {
    Menu {
      Picker(selection: $model.filter) {
        Label {
          Text(.Library.allNotes)
        } icon: {
          Image(systemName: "tray.full")
        }
        .tag(LibraryFilter.all)
        Label {
          Text(.Library.favoritesFilter)
        } icon: {
          Image(systemName: "star")
        }
        .tag(LibraryFilter.favorites)
        if !model.folders.isEmpty {
          Section {
            ForEach(model.folders, id: \.self) { name in
              Label {
                Text(verbatim: name)
              } icon: {
                Image(systemName: "folder")
              }
              .tag(LibraryFilter.folder(name))
            }
          } header: {
            Text(.Library.folders)
          }
        }
      } label: {
        Text(.Library.filterMenu)
      }
      .pickerStyle(.inline)
    } label: {
      Label {
        Text(.Library.filterMenu)
      } icon: {
        Image(
          systemName: model.filter == .all
            ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
      }
    }
    .accessibilityIdentifier("library.filter")
  }
}
