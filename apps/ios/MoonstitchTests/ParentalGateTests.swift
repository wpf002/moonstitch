import XCTest
@testable import Moonstitch

final class ParentalGateTests: XCTestCase {
    func testChallengesAreTwoDigitTimesTables() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let challenge = ParentalChallenge.random(using: &generator)
            XCTAssertTrue(ParentalChallenge.factors.contains(challenge.left))
            XCTAssertTrue(ParentalChallenge.factors.contains(challenge.right))
            XCTAssertTrue((36...81).contains(challenge.answer))
        }
    }

    func testAcceptsOnlyTheProduct() {
        let challenge = ParentalChallenge(left: 7, right: 8)
        XCTAssertTrue(challenge.accepts("56"))
        XCTAssertTrue(challenge.accepts(" 56 "))
        XCTAssertFalse(challenge.accepts("15"))
        XCTAssertFalse(challenge.accepts("78"))
        XCTAssertFalse(challenge.accepts(""))
        XCTAssertFalse(challenge.accepts("fifty-six"))
    }

    func testPolicyParsesTitleHeadingsBulletsAndParagraphs() {
        let blocks = PolicyBlock.parse("# Privacy Policy\n\nIntro line.\n\n## What Stays\n\n- Names\n- Voice\n")
        XCTAssertEqual(blocks.map(\.kind), [.title, .paragraph, .heading, .bullet, .bullet])
        XCTAssertEqual(blocks.map(\.text), ["Privacy Policy", "Intro line.", "What Stays", "Names", "Voice"])
    }

    func testBundledPolicyHasEverySection() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "privacy-policy", withExtension: "md"))
        let headings = PolicyBlock.parse(try String(contentsOf: url, encoding: .utf8))
            .filter { $0.kind == .heading }
            .map(\.text)
        XCTAssertTrue(headings.contains("What Our Server Receives"))
        XCTAssertTrue(headings.contains("What We Don't Do"))
    }
}
