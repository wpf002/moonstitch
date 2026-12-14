import XCTest
@testable import Moonstitch

final class WriteRetryTests: XCTestCase {
    func testRetriesDroppedConnectionsAndBusyUntilTheDeadline() {
        let early = Duration.seconds(10)
        XCTAssertTrue(WriteRetry.shouldRetry(URLError(.timedOut), elapsed: early))
        XCTAssertTrue(WriteRetry.shouldRetry(URLError(.networkConnectionLost), elapsed: early))
        XCTAssertTrue(WriteRetry.shouldRetry(APIError.server(code: "busy", message: "", status: 409), elapsed: early))
        XCTAssertFalse(WriteRetry.shouldRetry(URLError(.timedOut), elapsed: WriteRetry.deadline))
    }

    func testDoesNotRetryAnswersFromTheServer() {
        let early = Duration.seconds(10)
        XCTAssertFalse(WriteRetry.shouldRetry(APIError.server(code: "daily_limit", message: "", status: 429), elapsed: early))
        XCTAssertFalse(WriteRetry.shouldRetry(APIError.server(code: "generation_failed", message: "", status: 502), elapsed: early))
        XCTAssertFalse(WriteRetry.shouldRetry(URLError(.badURL), elapsed: early))
        XCTAssertFalse(WriteRetry.shouldRetry(APIError.badResponse, elapsed: early))
    }
}
