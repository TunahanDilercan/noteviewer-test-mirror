/// What the notes are for. Asked once on first launch and changeable in Make a Note with
/// AI, where it picks the last part of the prompt. Kept on the device only.
public enum StudyGoal: String, CaseIterable, Sendable {
  case exams
  case classes
  case work
}

/// Where the first note is. Decides what opens when the first-launch questions end.
public enum FirstNotePlace: String, CaseIterable, Sendable {
  case files
  case aiChat
  case nowhereYet
}

/// When the first-launch questions are shown.
public enum WelcomeRule {
  /// Only on a first launch that has nothing else to show. Someone who came with a file
  /// or a shared note sees that note, and an existing library needs no introduction.
  public static func shouldAsk(
    wasAskedBefore: Bool, noteCount: Int, isOpeningFile: Bool, hasWaitingShares: Bool
  ) -> Bool {
    !wasAskedBefore && noteCount == 0 && !isOpeningFile && !hasWaitingShares
  }
}
