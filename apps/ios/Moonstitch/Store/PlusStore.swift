import Observation
import StoreKit
import os

/// Moonstitch Plus through StoreKit 2. Every transaction goes to the server, which checks
/// Apple's signature and sets the plan; the app only shows what `GET /v1/me` reports.
@MainActor @Observable
final class PlusStore {
    static let yearlyID = "com.fotiventures.moonstitch.plus.yearly"
    static let monthlyID = "com.fotiventures.moonstitch.plus.monthly"
    static let productIDs: Set<String> = [yearlyID, monthlyID]

    enum Outcome { case subscribed, cancelled, pending }

    enum StoreError: LocalizedError {
        case unverified
        case productsMissing

        var errorDescription: String? {
            switch self {
            case .unverified: "The App Store couldn't confirm that purchase."
            case .productsMissing: "Plus isn't available right now. Try again later."
            }
        }
    }

    /// Yearly first.
    private(set) var products: [Product] = []
    private(set) var trialEligible = false

    private let account: Account
    private var updates: Task<Void, Never>?
    private static let log = Logger(subsystem: "com.fotiventures.moonstitch", category: "store")

    init(account: Account) {
        self.account = account
    }

    /// Listens for renewals, refunds, Ask to Buy approvals and family changes, then
    /// re-sends whatever the phone is entitled to so the server's expiry stays current.
    func start() async {
        if updates == nil {
            updates = Task { [weak self] in
                for await result in Transaction.updates {
                    await self?.handle(result)
                }
            }
        }
        await syncEntitlements()
    }

    func loadProducts() async throws {
        guard products.isEmpty else { return }
        let loaded = try await Product.products(for: Self.productIDs)
        guard !loaded.isEmpty else { throw StoreError.productsMissing }
        products = loaded.sorted { $0.id == Self.yearlyID && $1.id != Self.yearlyID }
        trialEligible = await loaded.first?.subscription?.isEligibleForIntroOffer ?? false
    }

    func purchase(_ product: Product) async throws -> Outcome {
        switch try await product.purchase() {
        case .success(let result):
            try await send(result)
            return .subscribed
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    /// Asks the App Store for this Apple ID's purchases, then re-checks them with the server.
    func restore() async throws {
        try await AppStore.sync()
        await syncEntitlements()
        await account.refresh()
    }

    private func syncEntitlements() async {
        for await result in Transaction.currentEntitlements {
            await handle(result)
        }
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        guard Self.productIDs.contains(result.unsafePayloadValue.productID) else { return }
        do {
            try await send(result)
        } catch {
            Self.log.error("subscription sync failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The transaction is finished only after the server accepts it, so a failed upload is
    /// redelivered by `Transaction.updates` on the next launch.
    private func send(_ result: VerificationResult<Transaction>) async throws {
        guard case .verified(let transaction) = result else { throw StoreError.unverified }
        let me = try await APIClient.shared.verifySubscription(signedTransaction: result.jwsRepresentation)
        account.update(me)
        await transaction.finish()
    }
}
