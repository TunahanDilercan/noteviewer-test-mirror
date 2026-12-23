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
    if hasWriting { noteIDs.insert(noteID) } else { noteIDs.remove(noteID) }
  }
}

extension PKDrawing {
  /// Nothing left to see: never drawn on, or everything was erased.
  nonisolated static func isBlank(_ data: Data) -> Bool {
    guard let drawing = try? PKDrawing(data: data) else { return data.isEmpty }
    return drawing.strokes.isEmpty || drawing.bounds.isEmpty
  }
}
