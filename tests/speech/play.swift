import AVFoundation

/// Plays the sets into the app's own Ears, never the microphone. Usage: play sets.jsonl <speed> [set,set] [max clips per set]
/// `ms` is key-up to final text; `first` is first sound to first words; `live` is what the screen showed at key-up.
struct Clip: Decodable { let set, id, wav, ref: String; let seconds: Double }
struct Line: Encodable { let set, id, text: String; let ms, first: Double; let live: String; let unsure: [String] }

@main @MainActor struct Bench {
    static func main() async throws {
        let args = CommandLine.arguments, speed = Double(args[2])!
        var clips = try String(contentsOfFile: args[1], encoding: .utf8).split(separator: "\n").map { try JSONDecoder().decode(Clip.self, from: Data($0.utf8)) }
        if args.count > 3 { clips = clips.filter { args[3].split(separator: ",").contains(Substring($0.set)) } }
        if args.count > 4 { var seen: [String: Int] = [:]; clips = clips.filter { seen[$0.set, default: 0] += 1; return seen[$0.set]! <= Int(args[4])! } }
        let feed = FileFeed(speed: speed)
        let ears = Ears(source: AudioSource(start: feed.start, stop: feed.stop))
        ears.warm()
        if let models = ProcessInfo.processInfo.environment["MODELS"] {
            let scribe = Scribe(models: URL(filePath: models))
            while scribe.start("en", onHeard: { _ in }) == nil { try await Task.sleep(for: .milliseconds(100)) }
            ears.scribe = scribe
        }
        defer { ears.scribe?.close() }
        try await Task.sleep(for: .seconds(1))
        for clip in clips {
            feed.file = URL(fileURLWithPath: clip.wav)
            var first: ContinuousClock.Instant?, live = ""
            let begin = ContinuousClock.now
            try await ears.start(onText: { first = first ?? .now; live = $0 }, onLevel: { _ in })
            await feed.finished()
            let shown = live, up = ContinuousClock.now
            let text = await ears.stop()
            let line = Line(set: clip.set, id: clip.id, text: text, ms: (.now - up) / .milliseconds(1), first: first.map { ($0 - begin) / .milliseconds(1) } ?? -1, live: shown, unsure: ears.unsure)
            print(String(data: try JSONEncoder().encode(line), encoding: .utf8)!)
            if speed == 1 { try await Task.sleep(for: .milliseconds(300)) }  // the next recogniser is being made, as it would be in use
        }
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        FileHandle.standardError.write(Data("cpu \(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) s, peak \(usage.ru_maxrss >> 20) MB\n".utf8))
    }
}

/// A file in 20 ms chunks, as the microphone would deliver it.
final class FileFeed: @unchecked Sendable {
    var file = URL(fileURLWithPath: "/dev/null")
    private let speed: Double
    private var done = AsyncStream<Void>.makeStream()
    init(speed: Double) { self.speed = speed }

    @Sendable func start(_ sink: @escaping AudioSource.Sink, _ started: @escaping @Sendable (Error?) -> Void) {
        done = AsyncStream<Void>.makeStream()
        let audio = try! AVAudioFile(forReading: file), signal = done.continuation
        started(nil)
        Thread.detachNewThread { [speed] in
            let chunk = AVAudioFrameCount(audio.processingFormat.sampleRate / 50)
            var next = ContinuousClock.now
            while audio.framePosition < audio.length {
                let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: chunk)!
                try! audio.read(into: buffer, frameCount: chunk)
                sink(buffer)
                next += .milliseconds(20 / speed)
                let wait = next - .now
                if wait > .zero { usleep(UInt32(wait / .microseconds(1))) }
            }
            signal.finish()
        }
    }
    @Sendable func stop(_ stopped: @escaping @Sendable () -> Void) { stopped() }
    func finished() async { for await _ in done.stream {} }
}
