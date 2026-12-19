import StoreKit
import Testing
@testable import Monetization

private enum TestFailure: Error { case disconnected }

@MainActor
private final class StoreFixture {
    var snapshot = ProStore.Snapshot()
    var syncError: Error?
    var duringRead: (() async -> Void)?
    var duringSync: (() async -> Void)?
    var finished: [UInt64] = []
    var unlockedAtFinish: [Bool] = []

    lazy var store = makeStore()

    private func makeStore() -> ProStore {
        ProStore(read: { [unowned self] in
            let result = snapshot
            let action = duringRead
            duringRead = nil
            await action?()
            return result
        }, sync: { [unowned self] in
            await duringSync?()
            if let syncError { throw syncError }
        })
    }

    func receipt(_ id: UInt64 = 1, verified: Bool = true, revoked: Bool = false) -> ProStore.Receipt {
        ProStore.Receipt(id: id, productID: ProStore.productID, type: .nonConsumable,
                         verified: verified, revoked: revoked) { [unowned self] in
            finished.append(id)
            unlockedAtFinish.append(store.isPro)
        }!
    }
}

@MainActor
@Suite("Voltsy lifetime access")
struct ProStoreTests {
    @Test func onlyRecognizesTheLifetimeProduct() {
        #expect(ProStore.Receipt(id: 1, productID: "different", type: .nonConsumable,
                                 verified: true, revoked: false) {} == nil)
        #expect(ProStore.Receipt(id: 1, productID: ProStore.productID, type: .consumable,
                                 verified: true, revoked: false) {} == nil)
    }

    @Test func noAdsOrStreakFinalizationAtLaunchOrDuringFailedRestore() async {
        let f = StoreFixture()
        #expect(f.store.access == .unresolved)
        #expect(f.store.access.weeklyFreezeCapacity == nil)
        f.duringRead = { #expect(f.store.access == .unresolved) }
        await f.store.refreshAccess()
        #expect(f.store.access == .free)
        #expect(f.store.access.weeklyFreezeCapacity == 1)
        f.syncError = TestFailure.disconnected
        f.duringSync = { #expect(f.store.access == .unresolved) }
        await f.store.restore()
        #expect(f.store.access == .unresolved)
        #expect(f.store.checkout == .restoreFailed)
        f.syncError = nil
        await f.store.restore()
        #expect(f.store.access == .free)
        #expect(f.store.checkout == .nothingToRestore)
    }

    @Test func canceledRestoreLeavesTheExistingAccessIntact() async {
        let f = StoreFixture()
        await f.store.refreshAccess()
        f.syncError = StoreKitError.userCancelled
        await f.store.restore()
        #expect(f.store.access == .free)
        #expect(f.store.checkout == .idle)
        f.snapshot.current = [f.receipt()]
        await f.store.refreshAccess()
        f.syncError = CancellationError()
        await f.store.restore()
        #expect(f.store.access == .pro)
        #expect(!f.store.purchaseInFlight)
    }

    @Test func cleanReadRecoversFromRestoreAndPurchaseFailures() async {
        let f = StoreFixture()
        await f.store.refreshAccess()
        f.syncError = TestFailure.disconnected
        await f.store.restore()
        #expect(f.store.checkout == .restoreFailed)
        await f.store.retryAccessIfNeeded()
        #expect(f.store.access == .free)
        #expect(f.store.checkout == .idle)
        await f.store.requestPurchase { throw TestFailure.disconnected }
        #expect(f.store.checkout == .purchaseFailed)
        #expect(f.store.access == .unresolved)
        await f.store.retryAccessIfNeeded()
        #expect(f.store.checkout == .idle)
        #expect(f.store.access == .free)
    }

    @Test func adAndLedgerPauseDoesNotSuppressKnownAlertThresholds() async {
        let f = StoreFixture()
        #expect(f.store.alertAccess == .unresolved)
        await f.store.refreshAccess()
        await f.store.requestPurchase {
            #expect(f.store.access == .unresolved)
            #expect(f.store.alertAccess == .free)
            return .userCancelled
        }
        #expect(f.store.alertAccess == .free)
        #expect(f.store.access == .free)
        await f.store.requestPurchase { throw StoreKitError.userCancelled }
        #expect(f.store.access == .free)
        #expect(f.store.checkout == .idle)
    }

    @Test func retryCannotTurnAWaitingReceiptIntoAFreeAccount() async {
        let f = StoreFixture()
        f.snapshot.unfinished = [f.receipt()]
        await f.store.refreshAccess()
        f.snapshot.unfinished = []
        await f.store.retryAccessIfNeeded()
        #expect(f.store.access == .unresolved)
        #expect(f.store.alertAccess == .unresolved)
        #expect(f.store.checkout == .awaitingAccess)
        #expect(f.finished.isEmpty)
    }

    @Test func coldStartProDoesNotDependOnAProductQuote() async {
        let f = StoreFixture()
        f.snapshot.current = [f.receipt()]
        await f.store.refreshAccess()
        #expect(f.store.access == .pro)
        #expect(f.store.access.weeklyFreezeCapacity == 7)
        #expect(f.store.product == nil)
        #expect(f.finished.isEmpty)
    }

    @Test func delayedTransactionFinishesExactlyOnceAfterMatchingOwnership() async {
        let f = StoreFixture()
        let receipt = f.receipt()
        await f.store.handle(receipt)
        #expect(f.store.access == .unresolved)
        #expect(f.store.checkout == .awaitingAccess)
        #expect(f.finished.isEmpty)
        f.snapshot.current = [f.receipt(2)]
        await f.store.refreshAccess()
        #expect(f.finished.isEmpty)
        f.snapshot.current = [receipt]
        await f.store.refreshAccess()
        await f.store.handle(receipt)
        #expect(f.finished == [1])
        #expect(f.unlockedAtFinish == [true])
    }

    @Test func unverifiedTransactionsNeverUnlockOrFinish() async {
        let f = StoreFixture()
        f.snapshot.current = [f.receipt(verified: false)]
        await f.store.refreshAccess()
        #expect(f.store.access == .unresolved)
        f.snapshot.current = []
        await f.store.handle(f.receipt(verified: false, revoked: true))
        await f.store.restore()
        await f.store.retryAccessIfNeeded()
        #expect(f.store.checkout == .unverified)
        #expect(f.store.access == .unresolved)
        #expect(f.finished.isEmpty)
        f.snapshot.current = [f.receipt()]
        await f.store.handle(f.receipt())
        #expect(f.store.access == .pro)
        #expect(f.finished == [1])
    }

    @Test func unfinishedReceiptStopsRepeatCheckoutAndRecoversAfterLaunch() async {
        let f = StoreFixture()
        await f.store.refreshAccess()
        f.snapshot.unfinished = [f.receipt()]
        await f.store.requestPurchase { Issue.record("Opened a duplicate purchase"); return .userCancelled }
        #expect(f.store.access == .unresolved)
        #expect(f.finished.isEmpty)
        f.snapshot.current = f.snapshot.unfinished
        await f.store.refreshAccess()
        #expect(f.unlockedAtFinish == [true])
    }

    @Test func pendingApprovalSurvivesRestoreAndBlocksConcurrentPayment() async {
        let f = StoreFixture()
        await f.store.refreshAccess()
        await f.store.requestPurchase {
            #expect(f.store.access == .unresolved)
            await f.store.requestPurchase { Issue.record("Concurrent purchase"); return .userCancelled }
            return .pending
        }
        await f.store.restore()
        #expect(f.store.access == .unresolved)
        #expect(f.store.checkout == .pending)
        await f.store.retryAccessIfNeeded()
        #expect(f.store.checkout == .pending)
        #expect(f.store.access == .unresolved)
        await f.store.requestPurchase { Issue.record("Repeated Ask to Buy"); return .userCancelled }
        f.snapshot.current = [f.receipt()]
        await f.store.handle(f.receipt())
        #expect(f.store.access == .pro)
        #expect(f.store.checkout == .idle)
    }

    @Test func pendingApprovalKeepsAlertsLiveButNeverUnlocksOtherGates() async {
        let f = StoreFixture()
        await f.store.refreshAccess()
        f.duringRead = {
            #expect(f.store.alertAccess == .free)
            #expect(f.store.access == .unresolved)
        }
        await f.store.requestPurchase { .pending }
        #expect(f.store.alertAccess == .free)
        #expect(f.store.access.weeklyFreezeCapacity == nil)
        #expect(!AdGate.shouldShowAds(access: f.store.access, hasConsent: true,
                                      completedSessions: 8, graceSessions: 3))
        await f.store.retryAccessIfNeeded()
        #expect(f.store.alertAccess == .free)
        #expect(f.store.checkout == .pending)
        f.snapshot.current = [f.receipt()]
        await f.store.handle(f.receipt())
        #expect(f.store.alertAccess == .pro)
        await f.store.handle(f.receipt(revoked: true))
        #expect(f.store.alertAccess == .free)
    }

    @Test func transientFailuresKeepOnlyPreviouslyVerifiedThresholds() async {
        let f = StoreFixture()
        f.syncError = TestFailure.disconnected
        await f.store.restore()
        #expect(f.store.alertAccess == .unresolved)
        await f.store.retryAccessIfNeeded()
        await f.store.requestPurchase { throw TestFailure.disconnected }
        #expect(f.store.alertAccess == .free)
        #expect(f.store.access == .unresolved)
        await f.store.restore()
        #expect(f.store.alertAccess == .free)
        #expect(f.store.access == .unresolved)
    }

    @Test func refundWinsAgainstStaleOwnershipAndPreservesRepurchases() async {
        let f = StoreFixture()
        f.snapshot.current = [f.receipt()]
        await f.store.handle(f.receipt())
        await f.store.handle(f.receipt(revoked: true))
        await f.store.handle(f.receipt())
        #expect(f.store.access == .free)
        #expect(f.unlockedAtFinish == [true, false])
        f.snapshot.current.append(f.receipt(2))
        await f.store.handle(f.receipt(2))
        await f.store.handle(f.receipt(revoked: true))
        #expect(f.store.access == .pro)
        #expect(f.finished == [1, 1, 2])
    }

    @Test func delayedSnapshotCannotUndoARefund() async {
        let f = StoreFixture()
        f.snapshot.current = [f.receipt()]
        f.duringRead = {
            f.snapshot.current = []
            await f.store.handle(f.receipt(revoked: true))
        }
        await f.store.handle(f.receipt())
        #expect(f.store.access == .free)
        #expect(f.unlockedAtFinish == [false])
    }
}
