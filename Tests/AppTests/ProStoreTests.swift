import Core
import Foundation
import StoreKit
import StoreKitTest
import Testing

@testable import HTMLAIViewer

/// Local StoreKit tests against `Products.storekit` (no App Store account needed).
@MainActor
@Suite("Pro StoreKit", .serialized, .timeLimit(.minutes(2)))
struct ProStoreTests {
  private func makeSession() throws -> SKTestSession {
    let configuration = try #require(
      Bundle(for: StoreKitTestBundle.self).url(forResource: "Products", withExtension: "storekit"))
    let session = try SKTestSession(contentsOf: configuration)
    session.resetToDefaultState()
    session.clearTransactions()
    session.disableDialogs = true
    return session
  }

  private func reset(_ session: SKTestSession) {
    session.clearTransactions()
    session.resetToDefaultState()
  }

  /// Polls until `condition` holds (StoreKit delivers updates asynchronously).
  private func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<50 {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(100))
    }
    return condition()
  }

  @Test(
    "One-time purchase unlocks Pro, is found after restart, and can be revoked",
    .disabled(
      "Needs the StoreKit test environment of an Xcode run; headless CI loads no products (docs/reports/faz-3.1-pro.md)"
    )
  )
  func purchaseAndRevoke() async throws {
    let session = try makeSession()
    defer { reset(session) }

    let store = ProStore(isEnabled: true)
    await store.refresh()
    #expect(!store.canUseProFeatures)

    _ = try await session.buyProduct(identifier: ProStore.proProductID)
    await store.refresh()
    #expect(store.canUseProFeatures)

    let reopenedStore = ProStore(isEnabled: true)
    await reopenedStore.refresh()
    #expect(reopenedStore.ownsPro)

    let purchase = try #require(session.allTransactions().first)
    try session.refundTransaction(identifier: purchase.identifier)
    await reopenedStore.refresh()
    #expect(!reopenedStore.canUseProFeatures)
  }

  @Test(
    "Restore finds an existing purchase",
    .disabled(
      "Needs the StoreKit test environment of an Xcode run; headless CI loads no products (docs/reports/faz-3.1-pro.md)"
    )
  )
  func restore() async throws {
    let session = try makeSession()
    defer { reset(session) }

    _ = try await session.buyProduct(identifier: ProStore.proProductID)
    let store = ProStore(isEnabled: true)
    try await store.restore()
    #expect(store.ownsPro)
  }

  @Test(
    "Ask to Buy: pending until approved, then unlocked through Transaction.updates",
    .disabled(
      "Needs the StoreKit test environment of an Xcode run; headless CI loads no products (docs/reports/faz-3.1-pro.md)"
    )
  )
  func pendingApproval() async throws {
    let session = try makeSession()
    defer { reset(session) }
    session.askToBuyEnabled = true

    let store = ProStore(isEnabled: true)
    let product = try #require(try await Product.products(for: [ProStore.proProductID]).first)
    let result = try await product.purchase()
    guard case .pending = result else {
      Issue.record("Expected a pending purchase, got \(result)")
      return
    }
    await store.refresh()
    #expect(!store.ownsPro)

    let pending = try #require(session.allTransactions().first)
    try session.approveAskToBuyTransaction(identifier: pending.identifier)
    #expect(await eventually { store.ownsPro })
  }

  @Test("Buying before the product is loaded reports unavailable and stays locked")
  func purchaseWithoutProduct() async {
    let store = ProStore(isEnabled: true)
    #expect(await store.purchase() == .unavailable)
    #expect(!store.canUseProFeatures)
  }

  @Test("With the store disabled (no App Store product yet), Pro features stay available")
  func disabledStoreKeepsFeatures() async {
    let store = ProStore(isEnabled: false)
    await store.refresh()
    #expect(store.canUseProFeatures)
    #expect(!store.ownsPro)
  }
}

private final class StoreKitTestBundle: NSObject {}
