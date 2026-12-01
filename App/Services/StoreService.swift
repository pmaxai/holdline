import Foundation
import StoreKit
import HoldlineCore

/// StoreKit 2 purchases. Prices always come from StoreKit, never from code.
@MainActor
@Observable
final class StoreService {
    enum PurchaseOutcome {
        case success, pending, cancelled, failed
    }

    static let gemPackIDs = [
        "holdline.gems.pouch", "holdline.gems.bag", "holdline.gems.chest",
        "holdline.gems.crate", "holdline.gems.trove", "holdline.gems.vault",
    ]
    static let starterPackID = "holdline.starterpack"
    static let charterID = "holdline.charter"
    static var allIDs: [String] { gemPackIDs + [starterPackID, charterID] }

    private(set) var products: [String: Product] = [:]
    /// Names and prices shown instead of StoreKit's in demo mode only, for
    /// App Review screenshots taken on a simulator that has no App Store.
    var demoCatalog: [String: (name: String, price: String)]?
    private(set) var isLoading = false
    private(set) var loadFailed = false
    private(set) var purchasing: String?

    /// Credit a consumable. Return true when it was credited (or already had been).
    var onConsumable: ((_ productID: String, _ transactionID: UInt64) -> Void)?
    /// The full set of non-consumables the player owns right now.
    var onEntitlements: ((Set<String>) -> Void)?

    private var updates: Task<Void, Never>?

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
        Task {
            for await result in Transaction.unfinished {
                await handle(result)
            }
            await loadProducts()
            await refreshEntitlements()
        }
    }

    func product(_ id: String) -> Product? { products[id] }

    func price(_ id: String) -> String? { products[id]?.displayPrice ?? demoCatalog?[id]?.price }

    func displayName(_ id: String) -> String { products[id]?.displayName ?? demoCatalog?[id]?.name ?? "" }

    /// True once there is something to show: StoreKit's products or the demo catalog.
    var hasCatalog: Bool { !products.isEmpty || demoCatalog != nil }

    func loadProducts() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await Product.products(for: Self.allIDs)
            products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
            loadFailed = loaded.isEmpty
        } catch {
            loadFailed = true
        }
    }

    func purchase(_ id: String) async -> PurchaseOutcome {
        if products[id] == nil { await loadProducts() }
        guard let product = products[id], purchasing == nil else { return .failed }
        purchasing = id
        defer { purchasing = nil }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                let credited = await handle(verification)
                return credited ? .success : .failed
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

    /// Restore Purchases: syncs with the App Store, then re-reads entitlements.
    func restore() async -> Bool {
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            return true
        } catch {
            await refreshEntitlements()
            return false
        }
    }

    /// Reads non-consumables on every launch; this also handles restores and refunds.
    func refreshEntitlements() async {
        var owned: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.revocationDate == nil {
                owned.insert(transaction.productID)
            }
        }
        onEntitlements?(owned)
    }

    /// Grants only verified transactions, then finishes them.
    @discardableResult
    private func handle(_ result: VerificationResult<Transaction>) async -> Bool {
        guard case .verified(let transaction) = result else { return false }
        if transaction.revocationDate == nil {
            switch transaction.productType {
            case .consumable:
                onConsumable?(transaction.productID, transaction.id)
            case .nonConsumable:
                await refreshEntitlements()
            default:
                break
            }
        } else {
            await refreshEntitlements()
        }
        await transaction.finish()
        return transaction.revocationDate == nil
    }
}
