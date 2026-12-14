import AVFoundation
import Foundation

/// The Kokoro speakers shipped in the app bundle. Ids are positions in voices.bin.
enum KokoroCatalog {
    struct Speaker: Equatable {
        let id: Int32
        let name: String
        let language: String
        /// Lower plays first among equals; the warmest voices lead.
        let order: Int
    }

    static let modelFolder = "kokoro-int8-en-v0_19"
    static let voiceIDPrefix = "kokoro:"

    static let speakers: [Speaker] = [
        Speaker(id: 1, name: "Bella", language: "en-US", order: 0),
        Speaker(id: 2, name: "Nicole", language: "en-US", order: 1),
        Speaker(id: 3, name: "Sarah", language: "en-US", order: 2),
        Speaker(id: 4, name: "Sky", language: "en-US", order: 3),
        Speaker(id: 6, name: "Michael", language: "en-US", order: 4),
        Speaker(id: 5, name: "Adam", language: "en-US", order: 5),
        Speaker(id: 7, name: "Emma", language: "en-GB", order: 0),
        Speaker(id: 8, name: "Isabella", language: "en-GB", order: 1),
        Speaker(id: 9, name: "George", language: "en-GB", order: 2),
        Speaker(id: 10, name: "Lewis", language: "en-GB", order: 3),
    ]

    static func voiceID(for speaker: Speaker) -> String { voiceIDPrefix + String(speaker.id) }

    static func speakerID(fromVoiceID voiceID: String) -> Int32? {
        guard voiceID.hasPrefix(voiceIDPrefix) else { return nil }
        let id = Int32(voiceID.dropFirst(voiceIDPrefix.count))
        return speakers.contains { $0.id == id } ? id : nil
    }

    static func options(languagePrefix: String) -> [VoiceOption] {
        speakers
            .filter { $0.language.hasPrefix(languagePrefix) }
            .map { VoiceOption(id: voiceID(for: $0), name: $0.name, language: $0.language, tier: .natural, order: $0.order) }
    }
}

/// Runs the Kokoro model with sherpa-onnx, entirely on the phone. One model instance, one synthesis at a time.
actor KokoroEngine {
    static let shared = KokoroEngine()

    struct Clip {
        let samples: [Float]
        let sampleRate: Double
    }

    enum Failure: Error {
        case modelMissing
        case loadFailed
        case synthesisFailed
    }

    private static let threadCount: Int32 = 4
    /// Kokoro's own gap between clauses inside one sentence; the reader adds its own pause between sentences.
    private static let silenceScale: Float = 0.2
    private var tts: OpaquePointer?

    nonisolated static var modelDirectory: URL? {
        Bundle.main.url(forResource: KokoroCatalog.modelFolder, withExtension: nil)
    }

    nonisolated static var isAvailable: Bool { modelDirectory != nil }

    /// Loads the model ahead of the first page so the first sentence starts quickly.
    func prepare() throws {
        _ = try loadedModel()
    }

    func synthesize(_ text: String, speaker: Int32, speed: Float, trailingSilence: TimeInterval) throws -> Clip {
        let model = try loadedModel()
        var config = SherpaOnnxGenerationConfig()
        config.sid = speaker
        config.speed = speed
        config.silence_scale = Self.silenceScale
        let audio = text.withCString { SherpaOnnxOfflineTtsGenerateWithConfig(model, $0, &config, nil, nil) }
        guard let audio, let samples = audio.pointee.samples, audio.pointee.n > 0 else {
            if let audio { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
            throw Failure.synthesisFailed
        }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
        let sampleRate = Double(audio.pointee.sample_rate)
        var buffer = Array(UnsafeBufferPointer(start: samples, count: Int(audio.pointee.n)))
        buffer.append(contentsOf: repeatElement(0, count: Int(sampleRate * trailingSilence)))
        return Clip(samples: buffer, sampleRate: sampleRate)
    }

    private func loadedModel() throws -> OpaquePointer {
        if let tts { return tts }
        guard let directory = Self.modelDirectory else { throw Failure.modelMissing }
        let strings = [
            directory.appendingPathComponent("model.int8.onnx").path,
            directory.appendingPathComponent("voices.bin").path,
            directory.appendingPathComponent("tokens.txt").path,
            directory.appendingPathComponent("espeak-ng-data").path,
            "cpu",
        ].map { strdup($0) }
        defer { strings.forEach { free($0) } }

        var config = SherpaOnnxOfflineTtsConfig()
        config.model.kokoro.model = UnsafePointer(strings[0])
        config.model.kokoro.voices = UnsafePointer(strings[1])
        config.model.kokoro.tokens = UnsafePointer(strings[2])
        config.model.kokoro.data_dir = UnsafePointer(strings[3])
        config.model.kokoro.length_scale = 1.0
        config.model.provider = UnsafePointer(strings[4])
        config.model.num_threads = Self.threadCount
        config.max_num_sentences = 1
        config.silence_scale = Self.silenceScale

        guard let created = SherpaOnnxCreateOfflineTts(&config) else { throw Failure.loadFailed }
        tts = created
        return created
    }
}

/// Plays synthesized clips back to back, so later sentences can be generated while earlier ones play.
@MainActor
final class ClipPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let warmth = ClipPlayer.makeWarmth()
    private var format: AVAudioFormat?

    /// The int8 model adds hiss above ~7 kHz that reads as grain; a shelf and a gentle low-pass take it out.
    private static let shelfHz: Float = 7000
    private static let shelfCutDB: Float = -6
    private static let lowPassHz: Float = 10000
    /// Kokoro peaks near half scale, so it plays quieter than other audio without a lift.
    private static let gainDB: Float = 3

    private static func makeWarmth() -> AVAudioUnitEQ {
        let eq = AVAudioUnitEQ(numberOfBands: 2)
        eq.globalGain = gainDB
        let shelf = eq.bands[0]
        shelf.filterType = .highShelf
        shelf.frequency = shelfHz
        shelf.gain = shelfCutDB
        shelf.bypass = false
        let lowPass = eq.bands[1]
        lowPass.filterType = .lowPass
        lowPass.frequency = lowPassHz
        lowPass.bypass = false
        return eq
    }

    func schedule(_ clip: KokoroEngine.Clip, onPlayed: @escaping @Sendable () -> Void) throws {
        let format = try connect(sampleRate: clip.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(clip.samples.count)),
              let channel = buffer.floatChannelData?[0] else {
            throw KokoroEngine.Failure.synthesisFailed
        }
        buffer.frameLength = buffer.frameCapacity
        clip.samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: clip.samples.count) }
        if !engine.isRunning { try engine.start() }
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in onPlayed() }
        if !node.isPlaying { node.play() }
    }

    func stop() {
        node.stop()
    }

    private func connect(sampleRate: Double) throws -> AVAudioFormat {
        if let format, format.sampleRate == sampleRate { return format }
        guard let newFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw KokoroEngine.Failure.synthesisFailed
        }
        if format == nil {
            engine.attach(node)
            engine.attach(warmth)
        }
        engine.connect(node, to: warmth, format: newFormat)
        engine.connect(warmth, to: engine.mainMixerNode, format: newFormat)
        format = newFormat
        return newFormat
    }
}
