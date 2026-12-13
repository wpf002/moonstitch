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

final class NeuralVoiceTests: XCTestCase {
    func testNaturalVoicesRankBelowPersonalAboveSystem() {
        let voices = [
            VoiceOption(id: "ava", name: "Ava", language: "en-US", tier: .premium),
            VoiceOption(id: "kokoro:5", name: "Adam", language: "en-US", tier: .natural, order: 5),
            VoiceOption(id: "kokoro:1", name: "Bella", language: "en-US", tier: .natural, order: 0),
            VoiceOption(id: "mom", name: "Mom", language: "en-US", tier: .personal),
        ]
        let ranked = VoiceOption.ranked(voices, preferredLanguage: "en-US").map(\.id)
        XCTAssertEqual(ranked, ["mom", "kokoro:1", "kokoro:5", "ava"])
    }

    func testCatalogOffersBellaFirstForAmericanEnglish() {
        let ranked = VoiceOption.ranked(KokoroCatalog.options(languagePrefix: "en"), preferredLanguage: "en-US")
        XCTAssertEqual(ranked.first?.name, "Bella")
        XCTAssertEqual(ranked.count, 10)
        XCTAssertTrue(KokoroCatalog.options(languagePrefix: "fr").isEmpty)
    }

    func testVoiceIDRoundTripsToSpeaker() {
        XCTAssertEqual(KokoroCatalog.speakerID(fromVoiceID: "kokoro:2"), 2)
        XCTAssertNil(KokoroCatalog.speakerID(fromVoiceID: "kokoro:0"))
        XCTAssertNil(KokoroCatalog.speakerID(fromVoiceID: "com.apple.voice.compact.en-US.Samantha"))
    }

    func testPageSplitsIntoSentencesKeepingQuotes() {
        let page = "Maya waved. \"Are you lost?\" Maya whispered.\n\nThe comet blinked!"
        XCTAssertEqual(
            NarrationScript.sentences(in: page),
            ["Maya waved.", "\"Are you lost?\" Maya whispered.", "The comet blinked!"]
        )
    }

    func testBundledModelSpeaks() async throws {
        try XCTSkipUnless(KokoroEngine.isAvailable, "Run scripts/fetch-voice-model.sh first")
        let clip = try await KokoroEngine.shared.synthesize("Goodnight, moon.", speaker: 1, speed: 1, trailingSilence: 0)
        XCTAssertEqual(clip.sampleRate, 24_000)
        XCTAssertGreaterThan(clip.samples.count, 12_000)
        XCTAssertGreaterThan(clip.samples.map(abs).max() ?? 0, 0.05)
    }
}
