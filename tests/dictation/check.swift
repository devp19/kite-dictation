import AVFoundation
import AppKit

/// Stands in for app/Screen/Hands.swift: collects what would be typed, so no real app, key or clipboard is touched.
@MainActor enum Hands {
    static var selected = "", typed: [String] = []
    static func selectedText() async -> String? { selected.isEmpty ? nil : selected }
    static func insert(_ text: String) async throws -> String { typed.append(text); return text }
    static func corrections(of _: String, _: @MainActor ([String]) -> Void) async {}
}

/// Stands in for app/Screen/Context.swift: what is on the pretend screen.
@MainActor enum Context {
    static var names: [String] = []
    static func terms() async -> [String] { names }
    static func beside(_: [String]) async -> [String] { [] }
}

/// Plays a recording as if it were the microphone.
final class Tape: @unchecked Sendable {
    let file: AVAudioFile
    private var playing: Task<Void, Never>?
    init(_ path: String) { file = try! AVAudioFile(forReading: URL(filePath: path)) }
    var seconds: Double { Double(file.length) / file.processingFormat.sampleRate }

    @Sendable func start(_ sink: @escaping AudioSource.Sink, _ started: @escaping @Sendable (Error?) -> Void) {
        file.framePosition = 0
        started(nil)
        playing = Task.detached(priority: .userInitiated) { [file] in
            let step = AVAudioFrameCount(file.processingFormat.sampleRate / 50), begin = ContinuousClock.now
            var n = 0
            while !Task.isCancelled, file.framePosition < file.length {
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: step)!
                try? file.read(into: buffer, frameCount: step)
                sink(buffer)
                n += 1
                try? await Task.sleep(until: begin + .milliseconds(20 * n))
            }
        }
    }
    @Sendable func stop(_ stopped: @escaping @Sendable () -> Void) { playing?.cancel(); stopped() }
}

/// Holds the key of the real app over recordings and checks what it types, and how long after the key went up.
@main @MainActor enum Check {
    nonisolated(unsafe) static var tape: Tape!
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApplication.shared.setActivationPolicy(.accessory)
        Task { exit(await go() ? 0 : 1) }
        NSApplication.shared.run()
    }

    static func go() async -> Bool {
        let args = CommandLine.arguments
        App.models = URL(filePath: args[1])
        App.source = AudioSource(start: { tape.start($0, $1) }, stop: { tape.stop($0) })
        let app = App()
        while !app.ready { try? await Task.sleep(for: .milliseconds(50)) }
        while app.ears.scribe?.start("en", onHeard: { _ in }) == nil { try? await Task.sleep(for: .milliseconds(50)) }
        var good = true
        // file, selected text, names on screen, what must come out, or must not after a !
        for line in try! String(contentsOfFile: args[2], encoding: .utf8).split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            tape = Tape(f[0])
            UserDefaults.standard.register(defaults: ["words": !f[0].hasSuffix("list.aiff")])    // one of them with the words hidden
            (Hands.selected, Hands.typed, Context.names) = (f[1], [], f[2].split(separator: "|").map(String.init))
            app.began()
            if f[0].hasSuffix("free.aiff") {
                app.listenOn()
                if app.stage.label?.contains("when you’re done") != true { good = false; print("  FAIL ", "doesn’t say how to end it") }
            }
            try? await Task.sleep(for: .seconds(tape.seconds + 0.2))
            var shown = app.stage.presence.wantsCaption
            let up = ContinuousClock.now
            app.ended()
            if app.stage.label != nil { good = false; print("  FAIL ", "still says how to end it") }
            while Hands.typed.isEmpty, ContinuousClock.now - up < .seconds(20) {
                try? await Task.sleep(for: .milliseconds(5))
                shown = shown || app.stage.presence.wantsCaption
            }
            let took = ContinuousClock.now - up, text = Hands.typed.first ?? "", ok = !text.isEmpty && f[3...].allSatisfy { $0.hasPrefix("!") ? !text.contains($0.dropFirst()) : text.localizedCaseInsensitiveContains($0) }
            good = good && ok
            if shown != Menu.words { good = false; print("  FAIL ", "words shown: \(shown), wanted: \(Menu.words)") }
            print(ok ? "  ok   " : "  FAIL ", "\(Int(tape.seconds)) s of speech, \(text.split(whereSeparator: \.isWhitespace).count) words, typed \(took.formatted(.units(allowed: [.milliseconds]))) after the key  ", text.prefix(ok ? 90 : 4000))
        }
        app.applicationWillTerminate(.init(name: .init("")))
        return good
    }
}
