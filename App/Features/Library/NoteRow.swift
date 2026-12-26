import DesignSystem
import Persistence
import SwiftUI

/// One library row: avatar, title, relative date and status badges.
struct NoteRow: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  let note: NoteSummary
  var hasHandwriting = false
  var hasReminder = false
  /// The open note on iPad: its row is gray, and gray text on it is too faint to read.
  /// With a keyboard attached it has the accent colour (`RowInk`).
  var isSelected = false

  var body: some View {
    HStack(spacing: Spacing.s) {
      // At accessibility sizes the title needs the whole width.
      if !dynamicTypeSize.isAccessibilitySize {
        NoteAvatar(title: note.title)
      }
      VStack(alignment: .leading, spacing: Spacing.xxs) {
        NoteTitle(note: note)
          .font(.headline)
          .lineLimit(3)
        HStack(spacing: Spacing.xs) {
          Text(Self.shownDate(note.recency), format: .relative(presentation: .named))
            .font(.subheadline)
            .foregroundStyle(detail)
            // A second line rather than a cut one, beside the badges at large text sizes.
            .fixedSize(horizontal: false, vertical: true)
          if let folder = note.folder {
            // Not a Label: a list row gives its title its own color and wide spacing.
            HStack(spacing: Spacing.xxs) {
              Image(systemName: "folder")
                .accessibilityHidden(true)
              Text(verbatim: folder)
            }
            .font(.subheadline)
            .foregroundStyle(detail)
            .lineLimit(1)
          }
          if hasHandwriting {
            Image(systemName: "pencil.and.scribble")
              .foregroundStyle(RowInk(.tint))
              .accessibilityLabel(Text(.Library.hasHandwriting))
          }
          if hasReminder {
            Image(systemName: "bell.fill")
              .foregroundStyle(detail)
              .accessibilityLabel(Text(.Library.hasReminder))
          }
          if note.isFavorite {
            Image(systemName: "star.fill")
              .foregroundStyle(RowInk(Color.yellow))
              .accessibilityLabel(Text(.Library.isFavorite))
          }
          if note.requiresNetwork {
            Image(systemName: "wifi")
              .foregroundStyle(detail)
              .accessibilityLabel(Text(.Library.needsNetwork))
          }
        }
        .imageScale(.small)
      }
      // The selected row of an iPad sidebar tints its text; the tinted date was too faint to read.
      .foregroundStyle(RowInk(Color.primary), RowInk(Color.secondary))
      // Every separator starts at the title, whatever badges the row has.
      .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
    .padding(.vertical, Spacing.xxs)
    .accessibilityElement(children: .combine)
  }

  /// "Now" for the first minute: seconds would change with every redraw and say nothing.
  /// Also for a date ahead of the clock, after the user set it back.
  static func shownDate(_ date: Date, now: Date = .now) -> Date {
    now.timeIntervalSince(date) < 60 ? now : date
  }

  private var detail: RowInk { RowInk(isSelected ? Color.primary : Color.secondary) }
}

/// The note title, or a localized "Untitled note" when the document has none.
struct NoteTitle: View {
  let note: NoteSummary

  var body: some View {
    if note.title.isEmpty {
      Text(.Library.untitled)
    } else {
      Text(verbatim: note.title)
    }
  }
}

#Preview(traits: .sizeThatFitsLayout) {
  List {
    NoteRow(
      note: NoteSummary(title: "Mitoz ve Mayoz", source: .openIn, byteSize: 1, isFavorite: true),
      hasHandwriting: true)
    NoteRow(note: NoteSummary(title: "", source: .paste, byteSize: 1, requiresNetwork: true))
  }
}
