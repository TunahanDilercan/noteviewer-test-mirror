import Foundation
import Observation

/// A product as the purchase screen shows it.
public struct StoreProduct: Equatable, Sendable {
  public let id: String
  /// Localized price from the store, e.g. "$4.99".
  public let displayPrice: String

  public init(id: String, displayPrice: String) {
    self.id = id
    self.displayPrice = displayPrice
  }
}

/// What the purchase screen tells the user after Buy.
public enum PurchaseOutcome: Equatable, Sendable {
  case purchased
  /// Waiting for approval (Ask to Buy, a bank check); unlocked later by an update.
  case pending
  case cancelled
  /// The product is not loaded (store unreachable).
  case unavailable
  case failed
}

/// What a backend reports for one purchase attempt.
public enum BackendPurchaseResult: Equatable, Sendable {
  /// A verified transaction for the product, already finished.
  case verified
  /// The store returned a transaction that failed verification; nothing is unlocked.
  case unverified
  case pending
  case cancelled
  case failed
}

/// The store behind Pro: StoreKit today, RevenueCat later (docs/16, Phase 3.1). Keeps
/// `ProAccess` free of any store SDK, so its rules are tested with a fake on any OS.
public protocol PurchaseBackend: Sendable {
  /// Products the user owns now: verified and not refunded.
  func ownedProductIDs() async throws -> Set<String>
  func product(id: String) async -> StoreProduct?
  func purchase(productID: String) async -> BackendPurchaseResult
  /// Asks the store for the user's purchases again (Restore Purchases).
  func restore() async throws
  /// Yields whenever ownership may have changed (approval, refund, another device).
  func entitlementUpdates() -> AsyncStream<Void>
}

/// Whether Pro is unlocked, shared by every window.
///
/// While `isEnabled` is false (a build without the store product), every Pro feature
/// stays available, so a distribution build never locks users out. A failed or slow
/// check never takes Pro away: an error keeps the last known state, and an older check
/// that finishes after a newer one is ignored.
@MainActor
@Observable
public final class ProAccess {
  public let isEnabled: Bool
  public let productID: String
  public private(set) var ownsPro = false
  /// Loaded for display; nil while loading or when the store is unreachable.
  public private(set) var product: StoreProduct?

  /// Told when the offer was shown and when it was bought here, to count both on the
  /// device (`UsageCounts`).
  @ObservationIgnored public var onOffer: (@MainActor (_ wasBought: Bool) -> Void)?

  @ObservationIgnored private let backend: any PurchaseBackend
  @ObservationIgnored private var refreshVersion = 0
  // Lives as long as the access; the loop ends when `self` is gone.
  @ObservationIgnored private var updates: Task<Void, Never>?

  public init(isEnabled: Bool, productID: String, backend: any PurchaseBackend) {
    self.isEnabled = isEnabled
    self.productID = productID
    self.backend = backend
    guard isEnabled else { return }
    let stream = backend.entitlementUpdates()
    updates = Task { [weak self] in
      for await _ in stream {
        guard let self else { return }
        await self.refresh()
      }
    }
  }

  public var canUseProFeatures: Bool { !isEnabled || ownsPro }

  /// Re-reads ownership. Refunded purchases are not owned.
  public func refresh() async {
    guard isEnabled else { return }
    refreshVersion += 1
    let version = refreshVersion
    guard let owned = try? await backend.ownedProductIDs() else { return }
    guard version == refreshVersion else { return }
    ownsPro = owned.contains(productID)
  }

  /// Loads the product for display; leaves `product` nil when the store is unreachable.
  public func loadProduct() async {
    guard isEnabled, product == nil else { return }
    product = await backend.product(id: productID)
  }

  /// The offer is on screen. Not counted for someone who owns it already.
  public func wasShown() {
    if !ownsPro { onOffer?(false) }
  }

  public func purchase() async -> PurchaseOutcome {
    guard isEnabled, product != nil else { return .unavailable }
    switch await backend.purchase(productID: productID) {
    case .verified:
      onOffer?(true)
      await refresh()
      return .purchased
    case .unverified, .failed:
      return .failed
    case .pending:
      return .pending
    case .cancelled:
      return .cancelled
    }
  }

  public func restore() async throws {
    guard isEnabled else { return }
    try await backend.restore()
    await refresh()
  }
}
