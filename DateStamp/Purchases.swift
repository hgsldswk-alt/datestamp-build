import StoreKit
import SwiftUI

@MainActor
final class Purchases: ObservableObject {
    static let productID = "com.hgsldswk.datestamp.pro"

    @Published private(set) var entitlement = Entitlement()
    @Published private(set) var ready = false
    @Published private(set) var product: Product?
    @Published private(set) var busy = false
    @Published private(set) var loading = false
    @Published var message: String?

    private var listener: Task<Void, Never>?
    private var revision = 0

    deinit { listener?.cancel() }

    var hasPro: Bool { entitlement.hasPro }
    var displayPrice: String? { Launch.screenshots ? L.t("price.seed") : product?.displayPrice }

    func start() async {
        guard !ready, listener == nil else { return }
        if !Launch.seed, !Launch.freePeriod {
            listener = Task { [weak self] in
                for await update in StoreKit.Transaction.updates {
                    guard !Task.isCancelled else { return }
                    if case .verified(let transaction) = update { await self?.apply(transaction) }
                }
            }
            await refresh()
        }
        ready = true
    }

    private func refresh() async {
        revision += 1
        let generation = revision
        var purchased = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID, transaction.productType == .nonConsumable,
               transaction.revocationDate == nil, !transaction.isUpgraded {
                purchased = true
            }
        }
        guard revision == generation else { return }
        entitlement.purchasedPro = purchased
    }

    func loadProduct() async {
        guard !Launch.seed, product == nil, !loading, !busy else { return }
        loading = true
        defer { loading = false }
        message = nil
        do {
            product = try await Product.products(for: [Self.productID]).first { $0.type == .nonConsumable }
            if product == nil { message = L.t("purchase.catalog") }
        } catch {
            message = L.t("purchase.catalog")
        }
    }

    func buy() async {
        guard !busy, let product else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)): await apply(transaction)
            case .success(.unverified): message = L.t("purchase.verify")
            case .pending: message = L.t("purchase.pending")
            case .userCancelled: break
            @unknown default: message = L.t("purchase.verify")
            }
        } catch {
            message = L.t("purchase.error")
        }
    }

    func restore() async {
        guard !busy, !Launch.seed else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = L.t(hasPro ? "purchase.restored" : "purchase.none")
        } catch {
            message = L.t("purchase.restoreError")
        }
    }

    private func apply(_ transaction: StoreKit.Transaction) async {
        guard transaction.productID == Self.productID, transaction.productType == .nonConsumable else { return }
        revision += 1
        entitlement.purchasedPro = transaction.revocationDate == nil && !transaction.isUpgraded
        await transaction.finish()
        if !hasPro { await refresh() }
    }
}
