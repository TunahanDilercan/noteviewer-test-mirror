import CoreTransferable
import DesignSystem
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// An HTML or text file dragged in from Files or another app. The system's copy is gone
/// once the drop ends, so it is kept in a folder of its own until it was imported.
struct DroppedNote: Transferable {
  let url: URL

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(importedContentType: .html) { try keep($0) }
    FileRepresentation(importedContentType: .plainText) { try keep($0) }
  }

  private static func keep(_ received: ReceivedTransferredFile) throws -> DroppedNote {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appending(path: "Dropped-\(UUID().uuidString)")
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let copy = folder.appending(path: received.file.lastPathComponent)
    try files.copyItem(at: received.file, to: copy)
    return DroppedNote(url: copy)
  }

  @concurrent
  func discard() async {
    try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
  }
}

extension View {
  /// Notes can be dropped here; the area is outlined while one is held over it.
  func acceptsDroppedNotes(_ importNotes: @escaping ([DroppedNote]) -> Void) -> some View {
    modifier(DroppedNotesTarget(importNotes: importNotes))
  }
}

private struct DroppedNotesTarget: ViewModifier {
  @State private var isTargeted = false
  let importNotes: ([DroppedNote]) -> Void

  func body(content: Content) -> some View {
    content
      .dropDestination(for: DroppedNote.self) { notes, _ in
        importNotes(notes)
        return !notes.isEmpty
      } isTargeted: {
        isTargeted = $0
      }
      .overlay {
        if isTargeted {
          RoundedRectangle(cornerRadius: Radius.card)
            .strokeBorder(.tint, lineWidth: 3)
            .padding(Spacing.xs)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      }
  }
}
