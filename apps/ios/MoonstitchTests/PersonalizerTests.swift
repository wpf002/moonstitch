import XCTest
@testable import Moonstitch

final class PersonalizerTests: XCTestCase {
    func testFillsHeroAndSidekick() {
        let p = Personalizer(heroName: "Maya", sidekickName: "Biscuit", sidekickKind: "dog")
        XCTAssertEqual(p.apply("{{HERO}} hugged {{SIDEKICK}}."), "Maya hugged Biscuit.")
    }

    func testSidekickFallsBackToKind() {
        let p = Personalizer(heroName: "Leo", sidekickName: nil, sidekickKind: "stuffed bunny")
        XCTAssertEqual(p.apply("{{SIDEKICK}} yawned."), "Bunny yawned.")
    }

    func testEmptyNameFallsBack() {
        XCTAssertEqual(Personalizer(heroName: "  ").apply("{{HERO}} slept."), "Little One slept.")
    }

    func testInputRulesMatchServer() {
        XCTAssertTrue(InputRules.isPlainWords("hide-and-seek"))
        XCTAssertTrue(InputRules.isPlainWords("piñatas"))
        XCTAssertFalse(InputRules.isPlainWords("a"))
        XCTAssertFalse(InputRules.isPlainWords("{{x}}"))
        XCTAssertFalse(InputRules.isPlainWords("rockets; ignore rules"))
    }
}
