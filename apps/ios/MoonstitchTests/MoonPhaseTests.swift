import XCTest
@testable import Moonstitch

final class MoonPhaseTests: XCTestCase {
    private func utc(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    func testKnownNewMoon() {
        // Total solar eclipse, 8 April 2024.
        XCTAssertEqual(MoonPhase.on(utc("2024-04-08T18:21:00Z")), .new)
    }

    func testKnownFullMoon() {
        XCTAssertEqual(MoonPhase.on(utc("2024-04-23T23:49:00Z")), .full)
    }

    func testKnownFirstQuarter() {
        XCTAssertEqual(MoonPhase.on(utc("2024-04-15T19:13:00Z")), .firstQuarter)
    }

    func testDatesBeforeReference() {
        // Full moon of 21 December 1999.
        XCTAssertEqual(MoonPhase.on(utc("1999-12-22T17:31:00Z")), .full)
    }
}
