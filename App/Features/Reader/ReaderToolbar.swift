import DesignSystem
import SwiftUI
import TipKit

/// What the library can do with the note that is open.
struct ReaderNoteActions {
  let toggleFavorite: () -> Void
  let move: () -> Void
  let delete: () -> Void
}

/// The open note's bar. The Page | Write switch keeps its place in both views, so it
/// always says which one is shown and that the other is one tap away: handwriting is not
/// lost when the interactive page is back.
struct ReaderToolbar<Share: View, More: View>: ToolbarContent {
  @Environment(\.horizontalSizeClass) private var sizeClass
  let isWriting: Bool
  let isPreparing: Bool
  let controller: InkController
  let start: () -> Void
  let stop: () -> Void
  let shareMarked: () -> Void
  /// Reading: share the original file, and the More menu.
  @ViewBuilder let share: Share
  @ViewBuilder let more: More

  var body: some ToolbarContent {
    ToolbarItem(placement: .principal) {
      ReaderModeSwitch(
        isWriting: isWriting, isPreparing: isPreparing, isCompact: sizeClass != .regular,
        start: start, stop: stop)
    }
    if isWriting {
      ToolbarItemGroup(placement: .primaryAction) {
        InkUndoButtons(controller: controller)
      }
      ToolbarSpacer(.fixed, placement: .primaryAction)
      // While writing, sharing sends the page with the handwriting; the original file is
      // shared from the interactive page.
      ToolbarItem(placement: .primaryAction) {
        Button(action: shareMarked) {
          Label {
            Text(.Reader.inkShareMarked)
          } icon: {
            Image(systemName: "square.and.arrow.up")
          }
        }
        .accessibilityIdentifier("ink.shareMarked")
      }
    } else {
      ToolbarItemGroup(placement: .primaryAction) {
        share
        more
      }
    }
  }
}

/// Page | Write. Symbols on narrow windows, words where there is room.
private struct ReaderModeSwitch: View {
  let isWriting: Bool
  let isPreparing: Bool
  let isCompact: Bool
  let start: () -> Void
  let stop: () -> Void
  private let tip = WriteTip()

  var body: some View {
    Picker(selection: selection) {
      segment(.Reader.modePage, symbol: "doc.text").tag(false)
      segment(.Reader.modeWrite, symbol: "pencil.tip").tag(true)
    } label: {
      Text(.Reader.modeLabel)
    }
    .pickerStyle(.segmented)
    .fixedSize()
    .disabled(isPreparing)
    .accessibilityIdentifier("reader.mode")
    .popoverTip(tip)
    .onChange(of: isWriting, initial: true) { _, isWriting in
      if isWriting { tip.invalidate(reason: .actionPerformed) }
    }
  }

  /// The switch moves only once the other view is really shown: the first time, writing
  /// needs a moment to lay the pages out, and it can fail.
  private var selection: Binding<Bool> {
    Binding(
      get: { isWriting },
      set: { wantsWriting in
        guard wantsWriting != isWriting else { return }
        if wantsWriting { start() } else { stop() }
      })
  }

  @ViewBuilder
  private func segment(_ title: LocalizedStringResource, symbol: String) -> some View {
    if isCompact {
      Image(systemName: symbol).accessibilityLabel(Text(title))
    } else {
      Text(title)
    }
  }
}

/// Points at the switch until writing was used once.
struct WriteTip: Tip {
  var title: Text { Text(.Reader.writeTipTitle) }
  var message: Text? { Text(.Reader.writeTipMessage) }
  var image: Image? { Image(systemName: "pencil.tip") }
}

private struct InkUndoButtons: View {
  let controller: InkController

  var body: some View {
    Button {
      controller.undo()
    } label: {
      Label {
        Text(.Reader.inkUndo)
      } icon: {
        Image(systemName: "arrow.uturn.backward")
      }
    }
    .accessibilityIdentifier("ink.undo")
    Button {
      controller.redo()
    } label: {
      Label {
        Text(.Reader.inkRedo)
      } icon: {
        Image(systemName: "arrow.uturn.forward")
      }
    }
    .accessibilityIdentifier("ink.redo")
  }
}
