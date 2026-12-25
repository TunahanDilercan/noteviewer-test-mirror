import Foundation
import Testing

@testable import Core

/// Pro purchase rules against a fake store: buy, restore, refund, Ask to Buy, errors.
/// StoreKit itself is covered by the app's StoreKit tests (Xcode) and Sandbox/TestFlight.
@MainActor
@Suite("ProAccess")
struct ProAccessTests {
  nonisolated static let pro = "com.example.pro"

  /// A store with one account: what it owns, what Buy answers, and an update stream.
  actor FakeStore: PurchaseBackend {
    var owned: Set<String> = []
    var productOnSale: StoreProduct? = StoreProduct(id: ProAccessTests.pro, displayPrice: "$4.99")
    var purchaseAnswer: BackendPurchaseResult = .verified
    var failsChecks = false
    var failsRestore = false
    var checks = 0
    /// When set, the next ownership check waits until `releaseCheck()`.
    var holdNextCheck = false
    private var heldCheck: CheckedContinuation<Void, Never>?
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
      (stream, continuation) = AsyncStream.makeStream(of: Void.self)
    }

    struct Offline: Error {}

    func ownedProductIDs() async throws -> Set<String> {
      checks += 1
      let snapshot = owned
      if holdNextCheck {
        holdNextCheck = false
        await withCheckedContinuation { heldCheck = $0 }
      }
      if failsChecks { throw Offline() }
      return snapshot
    }

    func product(id: String) async -> StoreProduct? { productOnSale }

    func purchase(productID: String) async -> BackendPurchaseResult {
      if purchaseAnswer == .verified { owned.insert(productID) }
      return purchaseAnswer
    }

    func restore() async throws {
      if failsRestore { throw Offline() }
    }

    nonisolated func entitlementUpdates() -> AsyncStream<Void> { stream }

    // Test controls
    func set(owned: Set<String>) { self.owned = owned }
    func set(answer: BackendPurchaseResult) { purchaseAnswer = answer }
    func set(failsChecks: Bool) { self.failsChecks = failsChecks }
    func set(failsRestore: Bool) { self.failsRestore = failsRestore }
    func set(productOnSale: StoreProduct?) { self.productOnSale = productOnSale }
    func holdNext() { holdNextCheck = true }
    func isHolding() -> Bool { heldCheck != nil }
    func releaseCheck() {
      heldCheck?.resume()
      heldCheck = nil
    }
    func notify() { continuation.yield() }
  }

  private func access(_ store: FakeStore, enabled: Bool = true) -> ProAccess {
    ProAccess(isEnabled: enabled, productID: Self.pro, backend: store)
  }

  /// Lets the update loop run (no fixed waits): yields until `condition` or gives up.
  private func settle(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<1_000 {
      if condition() { return true }
      await Task.yield()
    }
    return condition()
  }

  @Test("A build without the store product never locks anything and never asks the store")
  func disabledUnlocksEverything() async {
    let store = FakeStore()
    let pro = access(store, enabled: false)
    await pro.refresh()
    await pro.loadProduct()
    #expect(pro.canUseProFeatures)
    #expect(await pro.purchase() == .unavailable)
    #expect(await store.checks == 0)
  }

  @Test("Buying before the product is loaded reports unavailable and stays locked")
  func purchaseWithoutProduct() async {
    let store = FakeStore()
    await store.set(productOnSale: nil)
    let pro = access(store)
    await pro.loadProduct()
    #expect(pro.product == nil)
    #expect(await pro.purchase() == .unavailable)
    #expect(!pro.canUseProFeatures)
  }

  @Test("The offer is told apart from a purchase, and an owner is not offered anything")
  func offerIsReported() async {
    let store = FakeStore()
    let pro = access(store)
    var told: [Bool] = []
    pro.onOffer = { told.append($0) }
    pro.wasShown()
    await pro.loadProduct()
    #expect(await pro.purchase() == .purchased)
    pro.wasShown()
    #expect(told == [false, true])
  }

  @Test("Buy unlocks Pro; a new launch finds it; Restore finds it after reinstalling")
  func purchaseAndRestore() async throws {
    let store = FakeStore()
    let pro = access(store)
    await pro.refresh()
    #expect(!pro.canUseProFeatures)
    await pro.loadProduct()
    #expect(pro.product?.displayPrice == "$4.99")

    #expect(await pro.purchase() == .purchased)
    #expect(pro.canUseProFeatures)

    let nextLaunch = access(store)
    await nextLaunch.refresh()
    #expect(nextLaunch.ownsPro)

    let reinstalled = access(store)
    try await reinstalled.restore()
    #expect(reinstalled.ownsPro)
  }

  @Test("A refund locks Pro again when the store reports it")
  func refundLocks() async {
    let store = FakeStore()
    await store.set(owned: [Self.pro])
    let pro = access(store)
    await pro.refresh()
    #expect(pro.ownsPro)

    await store.set(owned: [])
    await store.notify()
    #expect(await settle { !pro.ownsPro }, "update stream re-checks ownership")
  }

  @Test("Ask to Buy: pending and locked until approved, then unlocked by the update")
  func askToBuy() async {
    let store = FakeStore()
    await store.set(answer: .pending)
    let pro = access(store)
    await pro.loadProduct()
    #expect(await pro.purchase() == .pending)
    #expect(!pro.canUseProFeatures)

    await store.set(owned: [Self.pro])  // the parent approves
    await store.notify()
    #expect(await settle { pro.ownsPro })
  }

  @Test("Cancelled, failed and unverified purchases unlock nothing")
  func nothingUnlocked() async {
    for (answer, outcome) in [
      (BackendPurchaseResult.cancelled, PurchaseOutcome.cancelled),
      (.failed, .failed), (.unverified, .failed),
    ] {
      let store = FakeStore()
      await store.set(answer: answer)
      let pro = access(store)
      await pro.loadProduct()
      #expect(await pro.purchase() == outcome)
      await pro.refresh()
      #expect(!pro.canUseProFeatures, "\(answer)")
    }
  }

  @Test("A failed check or restore never takes Pro away; the restore error is reported")
  func errorsKeepTheLastState() async {
    let store = FakeStore()
    await store.set(owned: [Self.pro])
    let pro = access(store)
    await pro.refresh()
    #expect(pro.ownsPro)

    await store.set(failsChecks: true)
    await pro.refresh()
    #expect(pro.ownsPro, "offline: still unlocked")

    await store.set(failsRestore: true)
    await #expect(throws: FakeStore.Offline.self) { try await pro.restore() }
    #expect(pro.ownsPro)
  }

  @Test("An older check that finishes after a newer one is ignored")
  func staleCheckIsIgnored() async {
    let store = FakeStore()
    let pro = access(store)
    await store.holdNext()
    let older = Task { await pro.refresh() }  // sees "not owned", then waits
    while !(await store.isHolding()) { await Task.yield() }

    await store.set(owned: [Self.pro])
    await pro.refresh()  // newer: owned
    #expect(pro.ownsPro)

    await store.releaseCheck()
    await older.value
    #expect(pro.ownsPro, "the older 'not owned' answer does not overwrite")
  }
}
