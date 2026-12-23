import Core
import DesignSystem
import SwiftUI

/// Two questions on a first launch, answered with one tap each and skippable at any time.
/// Both answers do something the user sees: the first picks the AI prompt, the second
/// opens the right way to the first note. Nothing is sold, sent or asked "just to know".
struct WelcomeSheet: View {
  static let wasAskedKey = "welcomeWasAsked"
  private enum Step: Int, CaseIterable {
    case goal
    case place
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @AppStorage(StudyGoal.storageKey) private var goal = StudyGoal.classes
  @State private var step = Step.goal
  @AccessibilityFocusState private var isTitleFocused: Bool

  /// Where the first note is; what follows opens after the sheet has closed.
  let onChoosePlace: (FirstNotePlace) -> Void

  var body: some View {
    ScrollView {
      Group {
        switch step {
        case .goal: goalQuestion
        case .place: placeQuestion
        }
      }
      .padding(Spacing.l)
      .readableContentWidth()
      .transition(.opacity)
    }
    .scrollBounceBehavior(.basedOnSize)
    .onChange(of: step) { isTitleFocused = true }
  }

  /// In the page, not in a bar: it grows with Dynamic Type, and the question stays in the
  /// same place when Back appears.
  private var progressRow: some View {
    HStack(spacing: Spacing.xs) {
      if step == .place {
        Button {
          show(.goal)
        } label: {
          Label {
            Text(.Welcome.back)
          } icon: {
            Image(systemName: "chevron.backward")
          }
          .labelStyle(.iconOnly)
          .frame(
            minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget,
            alignment: .leading
          )
          .contentShape(.rect)
        }
        .accessibilityIdentifier("welcome.back")
      }
      // Not secondary: at this size it is too faint on the gray sheet of an iPad.
      Text(.Welcome.progress(step.rawValue + 1, Step.allCases.count))
        .font(.subheadline)
    }
    .frame(minHeight: Metrics.minTapTarget)
  }

  private var skipButton: some View {
    Button {
      dismiss()
    } label: {
      Text(.Welcome.skip)
        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
        .contentShape(.rect)
    }
    .accessibilityIdentifier("welcome.skip")
  }

  private var goalQuestion: some View {
    question(.Welcome.goalTitle, message: .Welcome.goalMessage) {
      ForEach(StudyGoal.allCases, id: \.self) { option in
        OptionRow(
          systemImage: option.symbol, title: Text(option.title), detail: Text(option.detail)
        ) {
          goal = option
          show(.place)
        }
        .accessibilityIdentifier("welcome.goal.\(option.rawValue)")
      }
    }
  }

  private var placeQuestion: some View {
    question(.Welcome.placeTitle, message: nil) {
      ForEach(FirstNotePlace.allCases, id: \.self) { option in
        OptionRow(
          systemImage: option.symbol, title: Text(option.title), detail: Text(option.detail)
        ) {
          onChoosePlace(option)
          dismiss()
        }
        .accessibilityIdentifier("welcome.place.\(option.rawValue)")
      }
      Label {
        Text(.Welcome.placeShareHint)
          .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "square.and.arrow.up")
          .accessibilityHidden(true)
      }
      .font(.footnote)
      .foregroundStyle(.secondary)
      .padding(.top, Spacing.xs)
    }
  }

  private func question(
    _ title: LocalizedStringResource, message: LocalizedStringResource?,
    @ViewBuilder answers: () -> some View
  ) -> some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      progressRow
      Text(title)
        .font(.largeTitle.bold())
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($isTitleFocused)
        .accessibilityIdentifier("welcome.title")
      if let message {
        Text(message)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: Spacing.s) { answers() }
        .padding(.top, Spacing.m)
      skipButton
        .padding(.top, Spacing.s)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func show(_ next: Step) {
    withAnimation(reducesMotion ? nil : .easeInOut(duration: 0.2)) { step = next }
  }
}

extension StudyGoal {
  /// UserDefaults key; read by the welcome questions and Make a Note with AI.
  static let storageKey = "studyGoal"

  var title: LocalizedStringResource {
    switch self {
    case .exams: .Welcome.goalExams
    case .classes: .Welcome.goalClasses
    case .work: .Welcome.goalWork
    }
  }

  fileprivate var detail: LocalizedStringResource {
    switch self {
    case .exams: .Welcome.goalExamsDetail
    case .classes: .Welcome.goalClassesDetail
    case .work: .Welcome.goalWorkDetail
    }
  }

  fileprivate var symbol: String {
    switch self {
    case .exams: "checklist"
    case .classes: "book"
    case .work: "briefcase"
    }
  }

  /// The last part of the AI prompt.
  var promptFocus: LocalizedStringResource {
    switch self {
    case .exams: .Import.aiPromptFocusExams
    case .classes: .Import.aiPromptFocusClasses
    case .work: .Import.aiPromptFocusWork
    }
  }
}

extension FirstNotePlace {
  fileprivate var title: LocalizedStringResource {
    switch self {
    case .files: .Welcome.placeFiles
    case .aiChat: .Welcome.placeAI
    case .nowhereYet: .Welcome.placeNone
    }
  }

  fileprivate var detail: LocalizedStringResource {
    switch self {
    case .files: .Welcome.placeFilesDetail
    case .aiChat: .Welcome.placeAIDetail
    case .nowhereYet: .Welcome.placeNoneDetail
    }
  }

  fileprivate var symbol: String {
    switch self {
    case .files: "folder"
    case .aiChat: "text.bubble"
    case .nowhereYet: "pencil.and.scribble"
    }
  }
}

#Preview {
  WelcomeSheet { _ in }
}
