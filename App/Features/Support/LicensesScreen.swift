import DesignSystem
import ReaderKit
import SwiftUI

/// The licenses of the libraries the app carries for notes, as their authors wrote them.
struct LicensesScreen: View {
  @State private var licenses: [LibraryLicense] = []

  var body: some View {
    ScrollView {
      // Not lazy: that left the end of the screen empty until the first scroll.
      VStack(alignment: .leading, spacing: Spacing.xl) {
        ForEach(licenses) { license in
          Text(verbatim: license.name)
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("licenses.name")
          // One text per paragraph, so VoiceOver reads them one by one.
          ForEach(Array(license.paragraphs.enumerated()), id: \.offset) { index, paragraph in
            Text(verbatim: paragraph)
              .font(.footnote)
              .fixedSize(horizontal: false, vertical: true)
              // Two licenses share whole paragraphs: without a name of its own, a test takes
              // the one below the screen for the one on it.
              .accessibilityIdentifier("licenses.\(license.name).\(index)")
          }
        }
      }
      // The licenses are in English in every language of the app.
      .environment(\.layoutDirection, .leftToRight)
      .environment(\.locale, Locale(identifier: "en"))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Spacing.l)
      .readableContentWidth()
    }
    .navigationTitle(Text(.Support.licenses))
    .navigationBarTitleDisplayMode(.inline)
    .task { licenses = await LibraryLicense.all() }
  }
}

#Preview {
  NavigationStack { LicensesScreen() }
}
