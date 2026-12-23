import AVFoundation

/// The second pair of ears, in Rust: slower to show words than macOS, and right far more often. Everything stays on this Mac.
final class Scribe: @unchecked Sendable {
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    private var raw: OpaquePointer?
    @MainActor private var take: UInt64 = 0, onHeard: (@MainActor (String) -> Void)?
    /// Names that may be said in this recording, the likeliest first. They may come before it starts, or while it runs.
    @MainActor var names: [String] = [] { didSet { if names != oldValue { tell() } } }
    @MainActor private var end: AsyncStream<String?>.Continuation?, ending: AsyncStream<String?>?

    /// Fetches its model if it is not there yet, without a word.
    init(models: URL) { raw = kite_scribe_new(models.path, heard, Unmanaged.passUnretained(self).toOpaque()) }

    /// Must run before the process exits, like `Backend.close`.
    func close() {
        kite_scribe_free(raw)
        raw = nil
    }

    /// Itself, or nil when it cannot help this time.
    @MainActor func start(_ language: String, onHeard: @escaping @MainActor (String) -> Void) -> Scribe? {
        take += 1
        self.onHeard = onHeard
        (ending, end) = AsyncStream<String?>.makeStream()
        let ready = kite_scribe_start(raw, take, language)
        tell()
        return ready ? self : nil
    }
    @MainActor private func tell() { if !names.isEmpty { kite_scribe_names(raw, take, names.joined(separator: "\n")) } }

    func sound(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        kite_scribe_sound(raw, samples, Int(buffer.frameLength))
    }
    func finish() { kite_scribe_finish(raw) }

    /// All that was said. Nil when it could not be written down, or not in time.
    @MainActor func text() async -> String? {
        guard let ending, let end else { return nil }
        let late = Task { try await Task.sleep(for: .seconds(6)); end.finish() }
        defer { late.cancel() }
        for await text in ending { return text }
        return nil
    }

    @MainActor fileprivate func said(_ text: String?, in take: UInt64, all: Bool) {
        guard take == self.take else { return }
        if all { end?.yield(text) } else if let text { onHeard?(text) }
    }
}

/// Runs on the scribe's own thread, so it must not be isolated to the main actor.
private let heard: KiteHeard = { me, take, text, count, all in
    let string = text.map { String(decoding: UnsafeRawBufferPointer(start: $0, count: count), as: UTF8.self) }
    let scribe = Unmanaged<Scribe>.fromOpaque(me!).takeUnretainedValue()
    DispatchQueue.main.async { scribe.said(string, in: take, all: all) }
}
