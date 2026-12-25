import Core
import Foundation
import Observation
import PencilKit

/// Which notes have handwriting: the pencil mark in the library. Read from each note's
/// ink folder at launch, then kept current by the open notes' ink sessions.
@Observable
@MainActor
final class InkMarks {
  private(set) var noteIDs: Set<UUID> = []

  func set(_ hasWriting: Bool, for noteID: UUID) {
    set([noteID], written: hasWriting ? [noteID] : [])
  }

  /// `written` are the notes among `checked` that have writing. One change for all of them,
  /// and none when nothing is new: every change draws the whole library again.
  func set(_ checked: [UUID], written: Set<UUID>) {
    let new = noteIDs.subtracting(checked).union(written)
    if new != noteIDs { noteIDs = new }
  }
}

extension PKDrawing {
  /// Nothing left to see: never drawn on, or everything was erased.
  nonisolated static func isBlank(_ data: Data) -> Bool {
    guard let drawing = try? PKDrawing(data: data) else { return data.isEmpty }
    return drawing.strokes.isEmpty || drawing.bounds.isEmpty
  }
}
