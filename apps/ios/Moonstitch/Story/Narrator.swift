import AVFoundation
import Combine
import os

/// A voice the reader can use, reduced to what ranking needs.
struct VoiceOption: Identifiable, Hashable {
    enum Tier: Int, Comparable {
        case standard = 0, enhanced, premium, natural, personal
        static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }

        var label: String {
            switch self {
            case .standard: "Standard"
            case .enhanced: "Enhanced"
            case .premium: "Premium"
            case .natural: "Natural"
            case .personal: "Your Voice"
            }
        }
    }

    let id: String
    let name: String
    let language: String
    let tier: Tier
    /// Tie-breaker inside a tier; lower comes first.
    var order = 0

    /// MacinTalk and Eloquence voices are the old synthetic ones that sound robotic at bedtime.
    static let roboticFamilies = ["com.apple.speech.synthesis.voice.", "com.apple.eloquence."]

    static func isRobotic(identifier: String) -> Bool {
        roboticFamilies.contains { identifier.hasPrefix($0) }
    }

    /// Best first: personal, then natural, premium, enhanced, standard; the device's exact language before other accents.
    static func ranked(_ voices: [VoiceOption], preferredLanguage: String) -> [VoiceOption] {
        voices.sorted { a, b in
            if a.tier != b.tier { return a.tier > b.tier }
            let aExact = a.language == preferredLanguage, bExact = b.language == preferredLanguage
            if aExact != bExact { return aExact }
            if a.order != b.order { return a.order < b.order }
            return a.name < b.name
        }
    }
}

/// Builds the SSML the synthesizer reads: the story text, escaped, with a short rest after each sentence.
enum NarrationScript {
    static let sentencePauseSeconds: TimeInterval = 0.35
    static let sentencePause = "\(Int(sentencePauseSeconds * 1000))ms"

    /// Quoted questions and exclamations followed by these are mid-sentence, as in "Are you lost?" Maya whispered.
    private static let questionOrExclamationQuote = ["?\"", "!\"", "?\u{201D}", "!\u{201D}"]
    private static let openingQuotes: Set<Character> = ["\"", "\u{201C}"]

    /// Splits a page into sentences so the neural voice can start on the first while it writes the rest.
    /// A dialogue tag stays with its quote so the voice doesn't pause between them.
    static func sentences(in text: String) -> [String] {
        var result: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            guard let trimmed = sentence?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return }
            if let previous = result.last,
               questionOrExclamationQuote.contains(where: previous.hasSuffix),
               let first = trimmed.first, !openingQuotes.contains(first) {
                result[result.count - 1] = previous + " " + trimmed
            } else {
                result.append(trimmed)
            }
        }
        return result
    }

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

    nonisolated private static let log = Logger(subsystem: "com.fotiventures.moonstitch", category: "narrator")
    private static let voiceKey = "narratorVoice"
    /// Natural voices sound right near normal speed; compact ones need slowing to soften them.
    private static let naturalRate = AVSpeechUtteranceDefaultSpeechRate * 0.9
    private static let compactRate = AVSpeechUtteranceDefaultSpeechRate * 0.82
    /// Kokoro reads a touch quickly for bedtime.
    private static let neuralSpeed: Float = 0.9

    private let synth = AVSpeechSynthesizer()
    private let player = ClipPlayer()
    private var isPreview = false
    /// Bumped on every play and stop so callbacks from an older reading are ignored.
    private var playbackID = 0
    private var neuralTask: Task<Void, Never>?
    /// The opening sentence of the page likely to be read next, already synthesized so play starts at once.
    private var cued: CuedSentence?

    private struct CuedSentence {
        let sentence: String
        let speaker: Int32
        let clip: Task<KokoroEngine.Clip, Error>
    }

    override init() {
        super.init()
        synth.delegate = self
        refreshVoices()
        prepareNeuralVoice()
    }

    var hasNaturalVoice: Bool { voices.contains { $0.tier >= .enhanced } }

    func refreshVoices() {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let prefix = String(language.prefix(2))
        let options = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(prefix) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .filter { !VoiceOption.isRobotic(identifier: $0.identifier) }
            .map(Self.option(for:))
        let natural = KokoroEngine.isAvailable ? KokoroCatalog.options(languagePrefix: prefix) : []
        voices = VoiceOption.ranked(options + natural, preferredLanguage: language)
        let saved = UserDefaults.standard.string(forKey: Self.voiceKey)
        selected = voices.first { $0.id == saved } ?? voices.first
    }

    func choose(_ voice: VoiceOption, preview: String) {
        selected = voice
        UserDefaults.standard.set(voice.id, forKey: Self.voiceKey)
        stop()
        isPreview = true
        prepareNeuralVoice()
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

    /// Synthesizes the first sentence of a page in the background. Only the most recent cue is kept.
    func cue(_ text: String) {
        guard let speaker = neuralSpeaker, let first = NarrationScript.sentences(in: text).first else { return }
        if let cued, cued.sentence == first, cued.speaker == speaker { return }
        cued?.clip.cancel()
        cued = CuedSentence(sentence: first, speaker: speaker, clip: Task { try await Self.synthesize(first, speaker: speaker) })
    }

    private var neuralSpeaker: Int32? { selected.flatMap { KokoroCatalog.speakerID(fromVoiceID: $0.id) } }

    nonisolated private static func synthesize(_ sentence: String, speaker: Int32) async throws -> KokoroEngine.Clip {
        try await KokoroEngine.shared.synthesize(
            sentence, speaker: speaker, speed: neuralSpeed, trailingSilence: NarrationScript.sentencePauseSeconds)
    }

    /// Takes the cued clip when it matches, so the first sentence isn't synthesized twice.
    private func takeCued(_ sentence: String, speaker: Int32) -> Task<KokoroEngine.Clip, Error>? {
        guard let cued, cued.sentence == sentence, cued.speaker == speaker else { return nil }
        self.cued = nil
        return cued.clip
    }

    func stop() {
        playbackID += 1
        isPlaying = false
        neuralTask?.cancel()
        neuralTask = nil
        player.stop()
        synth.stopSpeaking(at: .immediate)
    }

    private func speak(_ text: String) {
        stop()
        activateAudio()
        isPlaying = true
        if let speaker = neuralSpeaker {
            speakNeural(text, speaker: speaker, playback: playbackID)
        } else {
            speakSystem(text, voice: selected)
        }
    }

    private func speakSystem(_ text: String, voice: VoiceOption?) {
        let utterance = AVSpeechUtterance(ssmlRepresentation: NarrationScript.ssml(for: text))
            ?? AVSpeechUtterance(string: text)
        utterance.voice = voice.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) }
        utterance.rate = (voice?.tier ?? .standard) >= .enhanced ? Self.naturalRate : Self.compactRate
        utterance.postUtteranceDelay = 0.6
        synth.speak(utterance)
    }

    private func speakNeural(_ text: String, speaker: Int32, playback: Int) {
        let sentences = NarrationScript.sentences(in: text)
        guard !sentences.isEmpty else { return finish(playback) }
        let opening = takeCued(sentences[0], speaker: speaker)
        neuralTask = Task { [weak self] in
            do {
                for (index, sentence) in sentences.enumerated() {
                    let clip = if index == 0, let opening {
                        try await opening.value
                    } else {
                        try await Self.synthesize(sentence, speaker: speaker)
                    }
                    guard let self, self.playbackID == playback else { return }
                    let isLast = index == sentences.count - 1
                    try self.player.schedule(clip) { [weak self] in
                        guard isLast else { return }
                        Task { @MainActor in self?.finish(playback) }
                    }
                }
            } catch {
                guard let self, self.playbackID == playback else { return }
                Self.log.error("Neural voice failed, using system voice: \(String(describing: error), privacy: .public)")
                self.player.stop()
                self.speakSystem(text, voice: self.voices.first { $0.tier != .natural })
            }
        }
    }

    private func finish(_ playback: Int) {
        guard playback == playbackID, isPlaying else { return }
        isPlaying = false
        if !isPreview { onPageFinished?() }
    }

    /// Loads the model in the background when a neural voice is picked, so play starts without a long wait.
    private func prepareNeuralVoice() {
        guard selected?.tier == .natural else { return }
        Task.detached(priority: .utility) {
            do {
                try await KokoroEngine.shared.prepare()
            } catch {
                Self.log.error("Neural voice failed to load: \(String(describing: error), privacy: .public)")
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish(self.playbackID) }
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
