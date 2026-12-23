import Core
import DesignSystem
import StoreKit
import SwiftUI

/// The one-time Pro purchase: what it unlocks, the price, buy and restore.
///
/// Built from our own views (not `ProductView`) so every state, including "product not
/// available", is localized, readable at any text size and passes the accessibility audit.
struct ProScreen: View {
  private enum Notice {
    case pending
    case noPurchases
    case failed
    case unavailable
  }

  @Environment(\.dismiss) private var dismiss
  @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 56
  @State private var notice: Notice?
  @State private var isWorking = false
  @State private var hasLoaded = false

  let store: ProStore
  /// What the user tapped to get here; nil from the library's menu.
  var wanted: ProFeature?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xl) {
          header
          benefits
          actions
        }
        .padding(Spacing.l)
        .readableContentWidth()
      }
      .navigationTitle(Text(.Store.proTitle))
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
          .accessibilityIdentifier("pro.close")
        }
      }
    }
    // Separate tasks: a store that is slow to say what is owned does not hold back the price.
    .task { await store.refresh() }
    .task {
      await store.loadProduct()
      hasLoaded = true
    }
    .task {
      // A store that never answers must not leave a spinner. The price still replaces the
      // message when it comes later.
      try? await Task.sleep(for: .seconds(10))
      hasLoaded = true
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Image(systemName: "star.circle.fill")
        .font(.system(size: heroSize))
        .foregroundStyle(.tint)
        .accessibilityHidden(true)
      Text(.Store.oneTimePurchase)
        .font(.title2.bold())
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var benefits: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      ForEach(ProFeature.listed(startingWith: wanted)) { feature in
        benefit(feature.title, systemImage: feature.symbol)
          .fontWeight(feature == wanted ? .semibold : .regular)
      }
      Text(.Store.staysFree)
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("pro.staysFree")
    }
  }

  private func benefit(_ text: LocalizedStringResource, systemImage: String) -> some View {
    Label {
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: systemImage)
        .foregroundStyle(.tint)
    }
    .font(.body)
  }

  @ViewBuilder
  private var actions: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      if store.ownsPro {
        Label {
          Text(.Store.active)
        } icon: {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.green)
        }
        .font(.headline)
        .accessibilityIdentifier("pro.active")
      } else {
        buyButton
      }

      if let notice, !store.ownsPro {
        Text(message(for: notice))
          .font(.footnote)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("pro.notice")
      }

      Button {
        Task { await restore() }
      } label: {
        Text(.Store.restore)
          .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
      }
      .buttonStyle(.bordered)
      .disabled(isWorking)
      .accessibilityIdentifier("pro.restore")
    }
  }

  @ViewBuilder
  private var buyButton: some View {
    if let product = store.product {
      Button {
        Task { await buy() }
      } label: {
        Group {
          if isWorking {
            ProgressView()
          } else {
            Text(.Store.buy(product.displayPrice))
          }
        }
        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
      }
      .mainActionStyle()
      .disabled(isWorking)
      .accessibilityIdentifier("pro.buy")
    } else if hasLoaded {
      Text(.Store.unavailable)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("pro.unavailable")
    } else {
      ProgressView()
        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
    }
  }

  private func message(for notice: Notice) -> LocalizedStringResource {
    switch notice {
    case .pending: .Store.pending
    case .noPurchases: .Store.noPurchases
    case .failed: .Store.tryAgain
    case .unavailable: .Store.unavailable
    }
  }

  private func buy() async {
    guard !isWorking else { return }
    isWorking = true
    notice = nil
    defer { isWorking = false }
    switch await store.purchase() {
    case .purchased, .cancelled: break
    case .pending: notice = .pending
    case .unavailable: notice = .unavailable
    case .failed: notice = .failed
    }
  }

  private func restore() async {
    guard !isWorking else { return }
    isWorking = true
    notice = nil
    defer { isWorking = false }
    do {
      try await store.restore()
      if !store.ownsPro { notice = .noPurchases }
    } catch {
      notice = .failed
    }
  }
}

#Preview {
  ProScreen(store: ProStore(isEnabled: false))
}
