import XCTest
@testable import Moonstitch

final class NarratorTests: XCTestCase {
    func testRankingPutsBestVoicesFirst() {
        let voices = [
            VoiceOption(id: "a", name: "Samantha", language: "en-US", tier: .standard),
            VoiceOption(id: "b", name: "Ava", language: "en-US", tier: .premium),
            VoiceOption(id: "c", name: "Serena", language: "en-GB", tier: .premium),
            VoiceOption(id: "d", name: "Mom", language: "en-US", tier: .personal),
            VoiceOption(id: "e", name: "Zoe", language: "en-US", tier: .enhanced),
        ]
        let ranked = VoiceOption.ranked(voices, preferredLanguage: "en-US").map(\.id)
        XCTAssertEqual(ranked, ["d", "b", "c", "e", "a"])
    }

    func testScriptPausesAfterSentences() {
        XCTAssertEqual(
            NarrationScript.ssml(for: "Hi. Bye!"),
            "<speak>Hi.<break time=\"350ms\"/> Bye!<break time=\"350ms\"/></speak>"
        )
    }

    func testScriptEscapesMarkup() {
        let ssml = NarrationScript.ssml(for: "Tom & <Jerry>")
        XCTAssertEqual(ssml, "<speak>Tom &amp; &lt;Jerry&gt;</speak>")
    }
}

final class RoboticVoiceTests: XCTestCase {
    func testLegacySyntheticVoicesAreRobotic() {
        XCTAssertTrue(VoiceOption.isRobotic(identifier: "com.apple.speech.synthesis.voice.Fred"))
        XCTAssertTrue(VoiceOption.isRobotic(identifier: "com.apple.eloquence.en-US.Grandma"))
    }

    func testModernVoicesAreKept() {
        XCTAssertFalse(VoiceOption.isRobotic(identifier: "com.apple.voice.compact.en-US.Samantha"))
        XCTAssertFalse(VoiceOption.isRobotic(identifier: "com.apple.voice.premium.en-US.Ava"))
    }
}
