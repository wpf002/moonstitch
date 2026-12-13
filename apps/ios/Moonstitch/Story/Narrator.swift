import AVFoundation
import Combine
import os

/// A voice the reader can use, reduced to what ranking needs.
struct VoiceOption: Identifiable, Hashable {
    enum Tier: Int, Comparable {
        case standard = 0, enhanced, premium, personal
        static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }

        var label: String {
            switch self {
            case .standard: "Standard"
            case .enhanced: "Enhanced"
            case .premium: "Premium"
            case .personal: "Your Voice"
            }
        }
    }

    let id: String
    let name: String
    let language: String
    let tier: Tier

    /// MacinTalk and Eloquence voices are the old synthetic ones that sound robotic at bedtime.
    static let roboticFamilies = ["com.apple.speech.synthesis.voice.", "com.apple.eloquence."]

    static func isRobotic(identifier: String) -> Bool {
        roboticFamilies.contains { identifier.hasPrefix($0) }
    }

    /// Best first: personal, then premium, enhanced, standard; the device's exact language before other accents.
    static func ranked(_ voices: [VoiceOption], preferredLanguage: String) -> [VoiceOption] {
        voices.sorted { a, b in
            if a.tier != b.tier { return a.tier > b.tier }
            let aExact = a.language == preferredLanguage, bExact = b.language == preferredLanguage
            if aExact != bExact { return aExact }
            return a.name < b.name
        }
    }
}

/// Builds the SSML the synthesizer reads: the story text, escaped, with a short rest after each sentence.
enum NarrationScript {
    static let sentencePause = "350ms"

    static func ssml(for text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
        var paced = ""
        for character in escaped {
            paced.append(character)
            if ".!?".contains(character) { paced += "<break time=\"\(sentencePause)\"/>" }
        }
        return "<speak>\(paced)</speak>"
    }
}

/// Reads pages aloud with an on-device voice. Free, offline, and nothing leaves the phone.
@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isPlaying = false
    @Published private(set) var voices: [VoiceOption] = []
    @Published private(set) var selected: VoiceOption?
    /// Called when a page finishes so the reader can turn to the next one.
    var onPageFinished: (() -> Void)?

    private static let log = Logger(subsystem: "com.fotiventures.moonstitch", category: "narrator")
    private static let voiceKey = "narratorVoice"
    /// Natural voices sound right near normal speed; compact ones need slowing to soften them.
    private static let naturalRate = AVSpeechUtteranceDefaultSpeechRate * 0.9
    private static let compactRate = AVSpeechUtteranceDefaultSpeechRate * 0.82

    private let synth = AVSpeechSynthesizer()
    private var isPreview = false

    override init() {
        super.init()
        synth.delegate = self
        refreshVoices()
    }

    var hasNaturalVoice: Bool { voices.contains { $0.tier >= .enhanced } }

    func refreshVoices() {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let prefix = String(language.prefix(2))
        let options = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(prefix) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .filter { !VoiceOption.isRobotic(identifier: $0.identifier) }
            .map(Self.option(for:))
        voices = VoiceOption.ranked(options, preferredLanguage: language)
        let saved = UserDefaults.standard.string(forKey: Self.voiceKey)
        selected = voices.first { $0.id == saved } ?? voices.first
    }

    func choose(_ voice: VoiceOption, preview: String) {
        selected = voice
        UserDefaults.standard.set(voice.id, forKey: Self.voiceKey)
        stop()
        isPreview = true
        speak(preview)
    }

    /// Asks once for the parent's own Personal Voice, made in Settings > Accessibility.
    func requestPersonalVoice() async {
        let status = await AVSpeechSynthesizer.requestPersonalVoiceAuthorization()
        if status == .authorized { refreshVoices() }
    }

    func play(_ text: String) {
        isPreview = false
        speak(text)
    }

    func stop() {
        isPlaying = false
        synth.stopSpeaking(at: .immediate)
    }

    private func speak(_ text: String) {
        activateAudio()
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(ssmlRepresentation: NarrationScript.ssml(for: text))
            ?? AVSpeechUtterance(string: text)
        let voice = selected.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) }
        utterance.voice = voice
        utterance.rate = (selected?.tier ?? .standard) >= .enhanced ? Self.naturalRate : Self.compactRate
        utterance.postUtteranceDelay = 0.6
        isPlaying = true
        synth.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.isPlaying else { return }
            self.isPlaying = false
            if !self.isPreview { self.onPageFinished?() }
        }
    }

    private func activateAudio() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            // Speech still plays through the default session; only ducking and background audio are lost.
            Self.log.error("Audio session setup failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func option(for voice: AVSpeechSynthesisVoice) -> VoiceOption {
        let tier: VoiceOption.Tier
        if voice.voiceTraits.contains(.isPersonalVoice) {
            tier = .personal
        } else {
            switch voice.quality {
            case .premium: tier = .premium
            case .enhanced: tier = .enhanced
            default: tier = .standard
            }
        }
        return VoiceOption(id: voice.identifier, name: voice.name, language: voice.language, tier: tier)
    }
}
