import StoreKit
import StoreKitTest
import XCTest
@testable import Moonstitch

@MainActor
final class PlusStoreTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "Moonstitch")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
    }

    func testOffersYearlyThenMonthlyWithAWeekFreeAndFamilySharing() async throws {
        let store = PlusStore(account: Account())
        try await store.loadProducts()

        XCTAssertEqual(store.products.map(\.id), [PlusStore.yearlyID, PlusStore.monthlyID])
        XCTAssertEqual(store.products.map(\.price), [Decimal(string: "49.99"), Decimal(string: "7.99")])
        XCTAssertEqual(store.products.map { $0.subscription?.subscriptionPeriod.unit }, [.year, .month])
        XCTAssertTrue(store.trialEligible)
        for product in store.products {
            XCTAssertTrue(product.isFamilyShareable)
            let trial = try XCTUnwrap(product.subscription?.introductoryOffer)
            XCTAssertEqual(trial.paymentMode, .freeTrial)
            XCTAssertEqual(trial.period.unit, .week)
            XCTAssertEqual(trial.period.value, 1)
        }
    }
}
