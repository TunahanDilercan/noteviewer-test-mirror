import SwiftUI

/// Reader toolbar buttons for Phase 1P: Write On, or (while writing) Undo, Redo, Share
/// with Handwriting and back to the Interactive Page.
struct InkToolbarButtons: View {
  let isWriting: Bool
  let isPreparing: Bool
  let controller: InkController
  let start: () -> Void
  let stop: () -> Void
  let shareMarked: () -> Void

  var body: some View {
    if isWriting {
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
      Button(action: shareMarked) {
        Label {
          Text(.Reader.inkShareMarked)
        } icon: {
          Image(systemName: "square.and.arrow.up")
        }
      }
      .accessibilityIdentifier("ink.shareMarked")
      Button(action: stop) {
        Label {
          Text(.Reader.interactivePage)
        } icon: {
          Image(systemName: "hand.tap")
        }
      }
      .accessibilityIdentifier("reader.interactivePage")
    } else {
      Button(action: start) {
        Label {
          Text(.Reader.writeOn)
        } icon: {
          Image(systemName: "pencil.tip.crop.circle")
        }
      }
      .disabled(isPreparing)
      .accessibilityIdentifier("reader.writeOn")
    }
  }
}
