import AVFoundation

/// Small sounds, made here from a few fading waves. There are no files.
@MainActor final class Sound {
    /// A part of a sound: a tone that slides from one pitch to another, or noise when both are 0.
    struct Wave {
        var at = 0.0, from = 0.0, to = 0.0
        var fade: Double, loud: Double
    }

    static let down = Sound(0.09, [Wave(fade: 0.0016, loud: 0.15), Wave(from: 210, to: 130, fade: 0.016, loud: 0.32), Wave(from: 1250, to: 1000, fade: 0.0035, loud: 0.10), Wave(at: 0.004, fade: 0.0010, loud: 0.06)])
    static let up = Sound(0.07, [Wave(fade: 0.0009, loud: 0.17), Wave(from: 460, to: 520, fade: 0.008, loud: 0.22), Wave(from: 2300, to: 2500, fade: 0.0028, loud: 0.13)])
    /// A switch, a poke at the cloud, and her panel coming out: the same as on the home page (site/sound.js).
    static let on = Sound(0.12, [Wave(fade: 0.001, loud: 0.14), Wave(from: 330, to: 300, fade: 0.01, loud: 0.2), Wave(at: 0.045, fade: 0.001, loud: 0.12), Wave(at: 0.045, from: 560, to: 620, fade: 0.012, loud: 0.2)])
    static let off = Sound(0.12, [Wave(fade: 0.001, loud: 0.14), Wave(from: 560, to: 500, fade: 0.01, loud: 0.2), Wave(at: 0.045, fade: 0.001, loud: 0.12), Wave(at: 0.045, from: 310, to: 250, fade: 0.014, loud: 0.24)])
    static let poke = Sound(0.26, [Wave(fade: 0.02, loud: 0.05), Wave(from: 420, to: 170, fade: 0.03, loud: 0.24), Wave(at: 0.07, from: 180, to: 330, fade: 0.035, loud: 0.17)])
    static let open = Sound(0.1, [Wave(from: 260, to: 560, fade: 0.022, loud: 0.2), Wave(fade: 0.002, loud: 0.05)])
    static let shut = Sound(0.05, [Wave(fade: 0.0008, loud: 0.09), Wave(from: 720, to: 640, fade: 0.006, loud: 0.09)])
    /// It worked: two warm notes.
    static let done = Sound(0.9, [(0.0, 659.3), (0.11, 987.8)].flatMap { at, pitch in
        [Wave(at: at, from: pitch, to: pitch, fade: 0.17, loud: 0.17), Wave(at: at, from: pitch * 2, to: pitch * 2, fade: 0.07, loud: 0.05), Wave(at: at, from: pitch / 2, to: pitch / 2, fade: 0.12, loud: 0.07)]
    })

    /// Tests make no noise.
    static var muted = false
    private static var allowed: Bool { !muted && UserDefaults.standard.object(forKey: "com.apple.sound.uiaudio.enabled") as? Bool ?? true }

    private let takes: [AVAudioPlayer], length: Double
    private var turn = 0

    init(_ length: Double, _ waves: [Wave]) {
        self.length = length
        // Three takes, a touch apart, so that no two presses in a row sound the same.
        takes = [1, 0.955, 1.04].compactMap { try? AVAudioPlayer(data: Self.wav(Self.samples(length, waves, pitch: $0))) }
        for take in takes { take.prepareToPlay() }
    }

    func play() {
        guard Self.allowed, !takes.isEmpty else { return }
        turn = (turn + 1) % takes.count
        takes[turn].currentTime = 0
        takes[turn].play()
    }

    static func samples(_ length: Double, _ waves: [Wave], pitch: Double) -> [Float] {
        let rate = 44_100.0, count = Int(length * rate)
        var out = [Float](repeating: 0, count: count), seed: UInt32 = 7
        for wave in waves {
            var phase = 0.0, low = 0.0
            for i in Int(wave.at * rate)..<count {
                let t = Double(i) / rate - wave.at, fade = exp(-t / wave.fade) * min(t / 0.0006, 1)
                if wave.from == 0 {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    low += (Double(seed) / Double(UInt32.max) * 2 - 1 - low) * 0.45    // softened, or it hisses
                    out[i] += Float(low * fade * wave.loud)
                } else {
                    phase += 2 * .pi * pitch * (wave.to + (wave.from - wave.to) * exp(-t / 0.012)) / rate
                    out[i] += Float(sin(phase) * fade * wave.loud)
                }
            }
        }
        for i in 0..<min(200, count) { out[count - 1 - i] *= Float(i) / 200 }
        return out
    }

    private static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data += Data("RIFF".utf8); put(36 + bytes); data += Data("WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(44_100)); put(UInt32(88_200)); put(UInt16(2)); put(UInt16(16))
        data += Data("data".utf8); put(bytes)
        for s in samples { put(Int16(max(-1, min(1, s)) * 32_000)) }
        return data
    }
}
