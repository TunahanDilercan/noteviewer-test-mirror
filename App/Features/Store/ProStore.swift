import Core
import Foundation
import StoreKit

/// Pro in this app: the rules live in Core's `ProAccess` (tested with a fake store on
/// any OS), and StoreKit sits behind it. RevenueCat replaces `StoreKitBackend` in Phase
/// 3.1 (docs/16) without changing the screens.
///
/// `isEnabled` comes from `PRO_STORE_ENABLED` (Debug: YES with the local StoreKit file,
/// Release: NO until the App Store Connect product exists). While disabled, every Pro
/// feature stays available, so a distribution build never locks users out.
typealias ProStore = ProAccess

extension ProAccess {
  static let proProductID = "com.example.noteviewer.pro"

  convenience init(isEnabled: Bool) {
    self.init(isEnabled: isEnabled, productID: Self.proProductID, backend: StoreKitBackend())
  }

  /// The store as configured for this build (`ProStoreEnabled` in Info.plist).
  static func fromBundle(_ bundle: Bundle = .main) -> ProAccess {
    ProAccess(isEnabled: bundle.object(forInfoDictionaryKey: "ProStoreEnabled") as? String == "YES")
  }
}

/// StoreKit 2 as a `PurchaseBackend`. Only verified, unrevoked transactions count.
struct StoreKitBackend: PurchaseBackend {
  func ownedProductIDs() async throws -> Set<String> {
    var owned: Set<String> = []
    for await result in Transaction.currentEntitlements {
      if case .verified(let transaction) = result, transaction.revocationDate == nil {
        owned.insert(transaction.productID)
      }
    }
    return owned
  }

  func product(id: String) async -> StoreProduct? {
    guard let product = try? await Product.products(for: [id]).first else { return nil }
    return StoreProduct(id: product.id, displayPrice: product.displayPrice)
  }

  func purchase(productID: String) async -> BackendPurchaseResult {
    guard let product = try? await Product.products(for: [productID]).first else {
      return .failed
    }
    do {
      switch try await product.purchase() {
      case .success(let verification):
        guard case .verified(let transaction) = verification, transaction.productID == productID
        else { return .unverified }
        await transaction.finish()
        return .verified
      case .pending:
        return .pending
      case .userCancelled:
        return .cancelled
      @unknown default:
        return .failed
      }
    } catch {
      return .failed
    }
  }

  func restore() async throws {
    try await AppStore.sync()
  }

  /// Approvals (Ask to Buy), refunds and purchases from other devices.
  func entitlementUpdates() -> AsyncStream<Void> {
    AsyncStream { continuation in
      let task = Task {
        for await result in Transaction.updates {
          if case .verified(let transaction) = result { await transaction.finish() }
          continuation.yield()
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}
