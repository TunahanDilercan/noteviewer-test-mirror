import DesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// All notes in one file, for a new device or just to be safe, and back again.
struct BackupScreen: View {
  @Environment(\.dismiss) private var dismiss
  @State private var model: BackupModel
  @State private var file: ExportedFile?
  @State private var isChoosingFile = false
  /// Called after a restore.
  private let restored: () async -> Void

  init(dependencies: AppDependencies, restored: @escaping () async -> Void) {
    _model = State(initialValue: BackupModel(dependencies: dependencies))
    self.restored = restored
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xl) {
          making
          restoring
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.l)
        .readableContentWidth()
      }
      .navigationTitle(Text(.Backup.title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .cancel) {
            dismiss()
          } label: {
            Label {
              Text(.Store.close)
            } icon: {
              Image(systemName: "xmark")
            }
            .labelStyle(.iconOnly)
          }
          .disabled(model.work != nil)
          .accessibilityIdentifier("backup.close")
        }
      }
    }
    .interactiveDismissDisabled(model.work != nil)
    .sheet(item: $file) { ActivitySheet(items: [$0.url]) }
    .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.zip]) { result in
      if case .success(let url) = result { restore(url) }
    }
    .onChange(of: model.outcome) { _, outcome in
      let lines = outcome?.lines ?? []
      guard !lines.isEmpty else { return }
      let text = lines.map { String(localized: $0) }.joined(separator: "\n")
      AccessibilityNotification.Announcement(text).post()
    }
  }

  private var making: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      Text(.Backup.message)
        .fixedSize(horizontal: false, vertical: true)
      Button {
        Task {
          if let url = await model.make() { file = ExportedFile(url: url) }
        }
      } label: {
        label(.Backup.makeAction, symbol: "square.and.arrow.up", isRunning: model.work == .making)
      }
      .buttonStyle(.borderedProminent)
      .disabled(model.work != nil)
      .accessibilityIdentifier("backup.make")
      if model.outcome?.isAboutMaking == true { outcome }
    }
  }

  private var restoring: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      Button {
        if let url = UITestSupport.latestBackup() {
          restore(url)
        } else {
          isChoosingFile = true
        }
      } label: {
        label(
          .Backup.restoreAction, symbol: "arrow.counterclockwise",
          isRunning: model.work == .restoring)
      }
      .buttonStyle(.bordered)
      .disabled(model.work != nil)
      .accessibilityIdentifier("backup.restore")
      Text(.Backup.restoreMessage)
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
      if model.outcome?.isAboutMaking == false { outcome }
    }
  }

  private var outcome: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      ForEach(Array((model.outcome?.lines ?? []).enumerated()), id: \.offset) { _, line in
        Text(line)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("backup.outcome")
  }

  private func restore(_ url: URL) {
    Task {
      await model.restore(from: url)
      await restored()
    }
  }

  private func label(
    _ title: LocalizedStringResource, symbol: String, isRunning: Bool
  ) -> some View {
    Label {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      if isRunning { ProgressView() } else { Image(systemName: symbol) }
    }
    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
  }
}

extension BackupModel.Outcome {
  var isAboutMaking: Bool {
    switch self {
    case .made, .makeFailed: true
    case .restored, .notABackup: false
    }
  }

  /// Nothing to say when all went well with making one: the share sheet is the answer.
  var lines: [LocalizedStringResource] {
    var lines: [LocalizedStringResource] = []
    switch self {
    case .made(let failed, let withoutAnswers, let withoutInk):
      if failed > 0 { lines.append(.Backup.failed(failed)) }
      if withoutAnswers > 0 { lines.append(.Backup.withoutAnswers(withoutAnswers)) }
      if withoutInk > 0 { lines.append(.Backup.withoutHandwriting(withoutInk)) }
    case .makeFailed:
      lines.append(.Backup.makeFailed)
    case .restored(let added, let kept, let failed, let withoutAnswers, let withoutInk):
      lines.append(.Backup.added(added))
      if kept > 0 { lines.append(.Backup.kept(kept)) }
      if failed > 0 { lines.append(.Backup.failed(failed)) }
      if withoutAnswers > 0 { lines.append(.Backup.withoutAnswers(withoutAnswers)) }
      if withoutInk > 0 { lines.append(.Backup.withoutHandwriting(withoutInk)) }
    case .notABackup:
      lines.append(.Backup.notABackup)
    }
    return lines
  }
}

#Preview {
  BackupScreen(dependencies: .inMemory()) {}
}
