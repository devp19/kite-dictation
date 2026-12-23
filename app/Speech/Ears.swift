import AVFoundation
import CoreAudio
import Speech
import Synchronization

/// Where sound comes from: the microphone, or a file in tests.
/// `start` and `stop` must take effect in the order they are called.
struct AudioSource: Sendable {
    typealias Sink = @Sendable (AVAudioPCMBuffer) -> Void
    var prepare: @Sendable () -> Void = {}
    var start: @Sendable (_ sink: @escaping Sink, _ started: @escaping @Sendable (Error?) -> Void) -> Void
    var stop: @Sendable (_ stopped: @escaping @Sendable () -> Void) -> Void

    static let microphone: AudioSource = {
        let mic = Microphone()
        return AudioSource(prepare: mic.prepare, start: mic.start, stop: mic.stop)
    }()
}

/// Turns speech into text while a key is held.
@MainActor final class Ears {
    enum Failure: Error { case noMicrophone, languageUnavailable }

    /// Words of this recording, or the last one, that may be wrong: on real speech a third of them are. Grows as words settle.
    /// (There is no list of names to listen for: SpeechTranscriber takes one, but on macOS 26.3 it changed 0 of 240 transcripts.)
    private(set) var unsure: [String] = []

    private struct Recognizer: Sendable {
        let analyzer: SpeechAnalyzer, transcriber: SpeechTranscriber, format: AVAudioFormat
    }
    @MainActor private final class Session {
        var settled = "", guess = ""
        var text: String { (settled + guess).trimmingCharacters(in: .whitespacesAndNewlines) }
        var feed: AsyncStream<AnalyzerInput>.Continuation?
        var scribe: Scribe?, copy: AsyncStream<AnalyzerInput>.Continuation?   // who hears it better, and the same sound for them
        var work: Task<Void, Error>?
        var heard = ContinuousClock.now  // when the recogniser last said something
        var upTo = 0.0                   // and how many seconds in that was
        nonisolated let recorded = Atomic(0)  // sound so far, in microseconds
        /// How long to wait for the next words before giving up on them. A busy Mac may be far behind: better late than cut short.
        var patience: Duration {
            text.isEmpty ? .seconds(2) : Double(recorded.load(ordering: .relaxed)) / 1e6 - upTo > 5 ? .seconds(5) : .milliseconds(350)
        }
    }

    private let source: AudioSource
    private var next: Task<Recognizer, Error>?
    private var session: Session?
    private weak var latest: Session?  // also while it finishes after `stop`

    /// Writes down what was said once it is there. Until then, and in other languages, macOS's own words have to do.
    var scribe: Scribe?

    init(source: AudioSource = .microphone) { self.source = source }

    /// Call at launch. Loads the speech model (downloading it once if needed); the mic stays off.
    func warm() {
        source.prepare()
        if next == nil { next = Self.recognizer() }
    }

    /// Sound is kept from this call on, even while the recogniser is still loading.
    /// `onText`: the live words. `onHeard`: what to read ahead of time.
    func start(onText: @escaping @MainActor (String) -> Void, onHeard: @escaping @MainActor (String) -> Void = { _ in }, onLevel: @escaping @MainActor (Float) -> Void) async throws {
        if session != nil { _ = await stop() }
        let mine = Session()
        (session, latest) = (mine, mine)
        unsure = []
        let code = (Self.language?.0 ?? .current).language.languageCode?.identifier ?? "en"
        mine.scribe = scribe?.start(code) { [weak self] in if self?.session === mine { onHeard($0) } }
        if let scribe = mine.scribe {
            let (sound, copy) = AsyncStream<AnalyzerInput>.makeStream()
            mine.copy = copy
            Task.detached(priority: .userInitiated) {
                let converter = Converter(to: Scribe.format)
                for await chunk in sound { if let b = converter.convert(chunk.buffer) { scribe.sound(b) } }
                scribe.finish()
            }
        }
        let copy = mine.copy
        let ready = next ?? Self.recognizer()
        next = nil
        let (audio, feed) = AsyncStream<AnalyzerInput>.makeStream()
        mine.feed = feed
        mine.work = Task {
            let r = try await ready.value
            let (input, out) = AsyncStream<AnalyzerInput>.makeStream()
            try await r.analyzer.start(inputSequence: input)
            Task.detached(priority: .userInitiated) {
                let converter = Converter(to: r.format)
                for await chunk in audio { if let b = converter.convert(chunk.buffer) { out.yield(AnalyzerInput(buffer: b)) } }
                out.finish()
                try await r.analyzer.finalizeAndFinishThroughEndOfInput()
            }
            for try await result in r.transcriber.results {
                let text = String(result.text.characters)
                (mine.heard, mine.upTo) = (.now, result.range.end.seconds)
                if result.isFinal {
                    mine.settled += text
                    mine.guess = ""
                    if latest === mine, mine.scribe == nil { unsure += doubts(in: result.text).filter { !unsure.contains($0) } }
                } else { mine.guess = text }
                if session === mine {
                    onText(mine.text)
                    if mine.scribe == nil { onHeard(mine.text) }
                }
            }
        }
        do {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                source.start({ [weak self] buffer in
                    mine.recorded.add(Int(Double(buffer.frameLength) / buffer.format.sampleRate * 1e6), ordering: .relaxed)
                    feed.yield(AnalyzerInput(buffer: buffer))
                    copy?.yield(AnalyzerInput(buffer: buffer))
                    // One level per 1/60 s, spread out in case the hardware delivers bigger chunks.
                    for (i, level) in levels(of: buffer).enumerated() {
                        DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) / 60) {
                            MainActor.assumeIsolated { if self?.session === mine { onLevel(level) } }
                        }
                    }
                }, { error in if let error { c.resume(throwing: error) } else { c.resume() } })
            }
            _ = try await ready.value
        } catch {
            if session === mine { _ = await stop() }
            throw error
        }
    }

    /// Closes the mic and returns the final transcript. Waits while words keep coming; if they stop, the latest guess has to do.
    func stop() async -> String {
        guard let mine = session else { return "" }
        session = nil
        await withCheckedContinuation { c in source.stop { c.resume() } }
        mine.feed?.finish()
        mine.copy?.finish()
        // Only when macOS heard something too: a cough or a fan is no sentence.
        if let scribe = mine.scribe, !mine.text.isEmpty, let text = await scribe.text(), !text.isEmpty {
            mine.work?.cancel()
            if next == nil { next = Self.recognizer() }
            return text
        }
        let (done, signal) = AsyncStream<Void>.makeStream()
        Task { _ = await mine.work?.result; signal.finish() }
        // With no text yet the recogniser is probably still loading, which is worth waiting for.
        mine.heard = .now
        let timeout = Task {
            while true {
                let left = mine.patience - (.now - mine.heard)
                if left <= .zero { break }
                try await Task.sleep(for: left)
            }
            signal.finish()
        }
        for await _ in done {}
        timeout.cancel()
        mine.work?.cancel()
        if next == nil { next = Self.recognizer() }
        // Nothing until just now: one short word, perhaps.
        if let scribe = mine.scribe, !mine.text.isEmpty, let text = await scribe.text(), !text.isEmpty { return text }
        return mine.text
    }

    /// Found once: checking for speech assets costs half a second, making a recogniser after that 3 ms.
    private static var language: (Locale, AVAudioFormat)?

    private static func recognizer() -> Task<Recognizer, Error> {
        Task(priority: .userInitiated) {
            func transcriber(_ locale: Locale) -> SpeechTranscriber {
                SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.transcriptionConfidence])
            }
            if language == nil {
                var locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current)
                if locale == nil { locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) }
                guard let locale else { throw Failure.languageUnavailable }
                let probe = transcriber(locale)
                if let install = try await AssetInventory.assetInstallationRequest(supporting: [probe]) { try await install.downloadAndInstall() }
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [probe]) else { throw Failure.languageUnavailable }
                language = (locale, format)
            }
            let (locale, format) = language!
            let listener = transcriber(locale)
            let analyzer = SpeechAnalyzer(modules: [listener], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
            try await analyzer.prepareToAnalyze(in: format)
            return Recognizer(analyzer: analyzer, transcriber: listener, format: format)
        }
    }
}

/// The words the recogniser gave less than 0.6, without their punctuation.
private func doubts(in text: AttributedString) -> [String] {
    text.runs.filter { ($0.transcriptionConfidence ?? 1) < 0.6 }
        .flatMap { text[$0.range].characters.split(whereSeparator: \.isWhitespace) }
        .map { String($0).trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
}

/// Loudness per 1/60 s: -52 dB (room tone) maps to 0, -12 dB (close speech) to 1.
private func levels(of buffer: AVAudioPCMBuffer) -> [Float] {
    guard let samples = buffer.floatChannelData?[0] else { return [] }
    let count = Int(buffer.frameLength), slice = max(1, Int(buffer.format.sampleRate / 60))
    return Swift.stride(from: 0, to: count, by: slice).compactMap { start in
        let end = min(start + slice, count)
        if end - start < slice / 2 && start > 0 { return nil }
        var sum: Float = 0
        for i in start..<end { sum += samples[i * buffer.stride] * samples[i * buffer.stride] }
        return min(1, max(0, (10 * log10(sum / Float(end - start) + 1e-9) + 52) / 40))
    }
}

/// Streaming sample-rate and format conversion; survives the input format changing midway.
private final class Converter {
    private let target: AVAudioFormat
    private var converter: AVAudioConverter?

    init(to target: AVAudioFormat) { self.target = target }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == target { return buffer }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.primeMethod = .none
        }
        let frames = Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(frames) + 64) else { return nil }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = pending == nil ? .noDataNow : .haveData
            defer { pending = nil }
            return pending
        }
        return out.frameLength > 0 ? out : nil
    }
}

/// The default input device. Runs only between start and stop, so the orange dot does too.
/// Everything happens on `queue`: starting audio hardware can block for 100 ms.
private final class Microphone: @unchecked Sendable {
    private let queue = DispatchQueue(label: "kite.microphone", qos: .userInteractive)
    private var engine: AVAudioEngine?
    private var device = AudioDeviceID(0)
    private var sink: AudioSource.Sink?
    private var observer: NSObjectProtocol?

    @Sendable func prepare() {
        queue.async { if Permissions.microphone.granted { self.current().prepare() } }
    }

    @Sendable func start(_ sink: @escaping AudioSource.Sink, _ started: @escaping @Sendable (Error?) -> Void) {
        queue.async {
            self.sink = sink
            do { try self.run(); started(nil) } catch { self.sink = nil; started(error) }
        }
    }

    @Sendable func stop(_ stopped: @escaping @Sendable () -> Void) {
        queue.async {
            if self.engine?.isRunning == true { usleep(25_000) }  // let the last tap buffer arrive
            self.sink = nil
            self.engine?.inputNode.removeTap(onBus: 0)
            self.engine?.stop()
            stopped()
            self.engine?.prepare()
        }
    }

    private func run() throws {
        guard Permissions.microphone.granted else { throw Ears.Failure.noMicrophone }
        let engine = current(), input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let sink else { throw Ears.Failure.noMicrophone }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable buffer, _ in sink(buffer) }
        engine.prepare()
        try engine.start()
    }

    /// The engine sticks to the device it was made with, so a new default device means a new engine.
    private func current() -> AVAudioEngine {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        if let engine, device == id { return engine }
        let fresh = AVAudioEngine()
        _ = fresh.inputNode
        engine = fresh
        device = id
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: fresh, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                if self.engine?.isRunning == true { return }  // a change the engine survived
                self.engine = nil
                if self.sink != nil { try? self.run() }  // unplugged mid-sentence: carry on with the new device
            }
        }
        return fresh
    }
}
