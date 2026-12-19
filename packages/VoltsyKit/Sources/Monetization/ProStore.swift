// StoreKit 2 is the source of truth for the lifetime unlock.
import Foundation
import StoreKit
import Observation

@MainActor
@Observable
public final class ProStore {
    public static let productID = "com.lawoflarge.voltsy.pro"

    public enum Access: Sendable {
        case unresolved, free, pro

        // Finalizing a day spends a freeze and cannot be undone on a later refresh.
        public var weeklyFreezeCapacity: Int? {
            switch self {
            case .unresolved: nil
            case .free: 1
            case .pro: 7
            }
        }
    }

    public enum Checkout {
        case idle, pending, awaitingAccess, unverified, purchaseFailed, restoreFailed, nothingToRestore
    }

    struct Receipt {
        enum State { case active, revoked, unverified }
        let id: UInt64
        let state: State
        let finish: @MainActor () async -> Void

        @MainActor
        init?(id: UInt64, productID: String, type: Product.ProductType, verified: Bool, revoked: Bool,
              finish: @escaping @MainActor () async -> Void) {
            guard productID == ProStore.productID, type == .nonConsumable else { return nil }
            self.id = id
            state = verified ? (revoked ? .revoked : .active) : .unverified
            self.finish = finish
        }

        @MainActor
        init?(_ result: VerificationResult<Transaction>) {
            let tx: Transaction
            let verified: Bool
            switch result {
            case .verified(let transaction): (tx, verified) = (transaction, true)
            case .unverified(let transaction, _): (tx, verified) = (transaction, false)
            }
            self.init(id: tx.id, productID: tx.productID, type: tx.productType,
                      verified: verified, revoked: tx.revocationDate != nil) { await tx.finish() }
        }
    }

    struct Snapshot {
        var current: [Receipt] = []
        var unfinished: [Receipt] = []
    }

    public private(set) var product: Product?
    public private(set) var purchaseInFlight = false
    public private(set) var loadingPrice = false
    public private(set) var checkout: Checkout = .idle
    public var displayPrice: String { product?.displayPrice ?? "" }
    public var isPro: Bool { !owned.isEmpty }
    public var access: Access {
        if isPro { return .pro }
        guard settled, !purchaseInFlight, checkout == .idle || checkout == .nothingToRestore
        else { return .unresolved }
        return .free
    }

    // Ask to Buy can stay pending for days. Keep only the last verified alert
    // thresholds through checkout. Ads, purchases and the ledger still use access.
    public private(set) var alertAccess: Access = .unresolved

    private var owned: Set<UInt64> = []
    private var settled = false
    private var waiting: [UInt64: Receipt] = [:]
    private var delivered: [UInt64: Receipt.State] = [:]
    private var revision = 0
    private let read: @MainActor () async -> Snapshot
    private let sync: @MainActor () async throws -> Void
    @ObservationIgnored private var updates: Task<Void, Never>?

    init(read: @escaping @MainActor () async -> Snapshot, sync: @escaping @MainActor () async throws -> Void) {
        self.read = read
        self.sync = sync
    }

    public convenience init() {
        self.init(read: {
            var snapshot = Snapshot()
            for await result in Transaction.unfinished {
                if let receipt = Receipt(result) { snapshot.unfinished.append(receipt) }
            }
            for await result in Transaction.currentEntitlements {
                if let receipt = Receipt(result) { snapshot.current.append(receipt) }
            }
            return snapshot
        }, sync: { try await AppStore.sync() })
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if let receipt = Receipt(result) { await self?.handle(receipt) }
            }
        }
        // A missing price must never delay existing owners' access.
        Task { await refreshAccess() }
    }

    deinit { updates?.cancel() }

    public func loadPrice() async {
        guard !loadingPrice, !purchaseInFlight, !isPro else { return }
        loadingPrice = true
        defer { loadingPrice = false }
        product = try? await Product.products(for: [Self.productID]).first {
            $0.id == Self.productID && $0.type == .nonConsumable &&
                !$0.displayPrice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public func purchase(_ offer: Product, ifPresented: () -> Bool) async {
        await requestPurchase {
            guard product == offer, offer.displayPrice == displayPrice, !loadingPrice, ifPresented()
            else { return .userCancelled }
            return try await offer.purchase()
        }
    }

    func requestPurchase(_ perform: @MainActor () async throws -> Product.PurchaseResult) async {
        guard access == .free else { return }
        purchaseInFlight = true
        defer { purchaseInFlight = false }
        guard await refreshAccess(), !isPro, checkout == .idle || checkout == .nothingToRestore else { return }
        checkout = .idle
        do {
            switch try await perform() {
            case .success(let result):
                if let receipt = Receipt(result) { await handle(receipt) }
                else if !isPro { checkout = .unverified }
            case .pending:
                if !isPro && checkout == .idle { checkout = .pending }
            case .userCancelled: break
            @unknown default:
                if !isPro && checkout == .idle { checkout = .purchaseFailed }
            }
        } catch StoreKitError.userCancelled {
            return
        } catch is CancellationError {
            return
        } catch {
            if !isPro && checkout == .idle { checkout = .purchaseFailed }
        }
    }

    public func restore() async {
        guard !purchaseInFlight else { return }
        purchaseInFlight = true
        defer { purchaseInFlight = false }
        let ticket = revision
        let synced: Bool
        do {
            try await sync()
            synced = true
        } catch StoreKitError.userCancelled {
            return
        } catch is CancellationError {
            return
        } catch {
            synced = false
        }
        guard !Task.isCancelled else { return }
        if revision != ticket && isPro { return }
        await refreshAccess(synced: synced)
    }

    public func retryAccessIfNeeded() async {
        guard access == .unresolved, !purchaseInFlight else { return }
        await refreshAccess()
    }

    func handle(_ receipt: Receipt) async {
        enqueue(receipt)
        await refreshAccess()
    }

    private func enqueue(_ receipt: Receipt) {
        let id = receipt.id
        guard delivered[id] != .revoked, waiting[id]?.state != .revoked else { return }
        if receipt.state == .unverified && waiting[id] != nil { return }
        waiting[id] = receipt
        if receipt.state == .revoked { owned.remove(id) }
    }

    @discardableResult
    func refreshAccess(synced: Bool? = nil) async -> Bool {
        // A refund or a purchase may supersede this snapshot while StoreKit suspends.
        settled = false
        revision += 1
        let ticket = revision
        let snapshot = await read()
        guard revision == ticket, !Task.isCancelled else { return false }
        for receipt in snapshot.unfinished { enqueue(receipt) }
        for receipt in snapshot.current where receipt.state == .revoked { enqueue(receipt) }

        owned = Set(snapshot.current.filter {
            $0.state == .active && waiting[$0.id]?.state != .revoked && delivered[$0.id] != .revoked
        }.map(\.id))
        var ready: [Receipt] = []
        for (id, receipt) in waiting where owned.contains(id) || receipt.state == .revoked {
            waiting[id] = nil
            guard receipt.state != .unverified, delivered[id] != receipt.state else { continue }
            delivered[id] = receipt.state
            ready.append(receipt)
        }
        if isPro {
            checkout = .idle
        } else if waiting.values.contains(where: { $0.state == .active }) {
            checkout = .awaitingAccess
        } else if !waiting.isEmpty || snapshot.current.contains(where: { $0.state == .unverified }) {
            checkout = .unverified
        } else if checkout != .pending {
            if ready.contains(where: { $0.state == .revoked }) { checkout = .idle }
            if let synced, checkout != .unverified {
                checkout = synced ? .nothingToRestore : .restoreFailed
            } else if checkout == .restoreFailed || checkout == .purchaseFailed {
                // A fresh, clean snapshot can clear a transport error. Pending
                // approvals and unverified or unfinished receipts remain blocked.
                checkout = .idle
            }
        }

        if isPro {
            alertAccess = .pro
        } else if checkout == .idle || checkout == .nothingToRestore ||
                    ready.contains(where: { $0.state == .revoked }) {
            alertAccess = .free
        }

        // Publish the verified unlock or refund before finishing that specific transaction.
        for receipt in ready { await receipt.finish() }
        guard revision == ticket else { return false }
        settled = true
        return true
    }
}
