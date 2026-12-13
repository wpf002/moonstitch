import AVFoundation
import Combine

/// Reads pages aloud with the on-device voice. Free, offline, and nothing leaves the phone.
@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isPlaying = false
    /// Called when a page finishes so the reader can turn to the next one.
    var onPageFinished: (() -> Void)?

    private let synth = AVSpeechSynthesizer()
    private var voice: AVSpeechSynthesisVoice?

    override init() {
        super.init()
        synth.delegate = self
        voice = Self.bestVoice()
    }

    func play(_ text: String) {
        activateAudio()
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.82 // unhurried, bedtime pace
        utterance.pitchMultiplier = 1.02
        utterance.postUtteranceDelay = 0.6
        isPlaying = true
        synth.speak(utterance)
    }

    func stop() {
        isPlaying = false
        synth.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.isPlaying else { return }
            self.isPlaying = false
            self.onPageFinished?()
        }
    }

    private func activateAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }

    /// Prefer a premium or enhanced voice in the user's language when one is installed.
    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let lang = AVSpeechSynthesisVoice.currentLanguageCode()
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == lang }
        return voices.first { $0.quality == .premium }
            ?? voices.first { $0.quality == .enhanced }
            ?? AVSpeechSynthesisVoice(language: lang)
    }
}
