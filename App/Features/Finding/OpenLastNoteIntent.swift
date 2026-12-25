import AppIntents

/// "Pick up where you left off" in Shortcuts, Siri, search and on the Action button.
struct OpenLastNoteIntent: AppIntent {
  // Not the generated symbol: the build reads this value from the source, so it must be
  // written out here.
  static let title: LocalizedStringResource = LocalizedStringResource(
    "continueTitle", table: "Library")
  static let supportedModes: IntentModes = .foreground

  @MainActor
  func perform() async throws -> some IntentResult {
    NoteRequests.shared.waiting = .last
    return .result()
  }
}

struct NoteShortcuts: AppShortcutsProvider {
  // The phrases are translated in `AppShortcuts.xcstrings`, the one catalog whose keys are
  // the English texts: the system looks them up by these words.
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: OpenLastNoteIntent(),
      phrases: ["Open my last note in \(.applicationName)"],
      shortTitle: LocalizedStringResource("continueTitle", table: "Library"),
      systemImageName: "book")
  }
}
