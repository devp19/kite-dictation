import AVFoundation
import AppKit

/// See platform-check.sh. Usage: check speech.aiff
@main @MainActor struct Check {
    static var failures = 0

    static func expect(_ ok: Bool, _ what: String) {
        print(ok ? "  ok   " : "  FAIL ", what)
        if !ok { failures += 1 }
    }

    static func time<T: Sendable>(_ what: String, _ work: () async throws -> T) async rethrows -> T {
        let start = ContinuousClock.now
        let result = try await work()
        print("  \(what): \((ContinuousClock.now - start).formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1))))")
        return result
    }

    static func main() async throws {
        let args = CommandLine.arguments
        print("Permissions:", Permissions.allCases.map { "\($0.rawValue)=\($0.granted)" }.joined(separator: " "))
        try await ears(URL(fileURLWithPath: args[1]))
        clipboard()
        keys()
        print(failures == 0 ? "All good" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    /// Whether macOS has a key watcher of ours, even one that is switched off.
    static func watching() -> Bool {
        var count: UInt32 = 0
        CGGetEventTapList(0, nil, &count)
        var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        CGGetEventTapList(count, &taps, &count)
        return taps.prefix(Int(count)).contains { $0.tappingProcess == getpid() }
    }

    static func ears(_ file: URL) async throws {
        print("Ears")
        for (name, speed, warm) in [("cold, real time", 1.0, false), ("warm, real time", 1.0, true), ("warm, 20x", 20.0, true)] {
            let feed = FileFeed(file, speed: speed)
            let ears = Ears(source: AudioSource(start: feed.start, stop: feed.stop))
            if warm { ears.warm(); try await Task.sleep(for: .seconds(1)) }
            var updates = 0, levels: [Float] = [], first: ContinuousClock.Instant?
            let begin = ContinuousClock.now
            try await ears.start(onText: { _ in updates += 1; first = first ?? .now }, onLevel: { levels.append($0) })
            await feed.finished()
            let text = await time("\(name): stop to final text") { await ears.stop() }
            print("    first words after \(first.map { "\($0 - begin)" } ?? "-"), \(updates) updates, \(levels.count) levels, peak \(levels.max() ?? 0)")
            print("    “\(text)”")
            expect(text.lowercased().contains("diagram") && text.lowercased().contains("head"), "first and last words survive")
        }
    }

    static func clipboard() {
        print("Hands, on a private pasteboard")
        let board = NSPasteboard(name: .init("kite.check.\(UUID())"))
        defer { board.releaseGlobally() }
        let a = NSPasteboardItem(), b = NSPasteboardItem()
        a.setString("hello", forType: .string)
        a.setData(Data([1, 2, 3]), forType: .init("com.example.private"))
        b.setString("<b>two</b>", forType: .html)
        board.clearContents()
        board.writeObjects([a, b])
        let saved = Hands.save(board) ?? []
        let count = Hands.put("dictated", on: board)
        expect(board.string(forType: .string) == "dictated" && board.types!.contains(.init("org.nspasteboard.ConcealedType")), "text goes on, flagged")
        expect(Hands.restore(saved, to: board, ifStill: count), "restores")
        let items = board.pasteboardItems ?? []
        expect(items.count == 2 && items[0].string(forType: .string) == "hello" && items[0].data(forType: .init("com.example.private")) == Data([1, 2, 3])
            && items[1].string(forType: .html) == "<b>two</b>", "every item and type is back")
        let again = Hands.save(board) ?? [], mine = Hands.put("dictated", on: board)
        board.clearContents()
        board.setString("copied by someone else", forType: .string)
        expect(!Hands.restore(again, to: board, ifStill: mine) && board.string(forType: .string) == "copied by someone else", "leaves a newer copy alone")
        print("    paste key code \(Hands.keyCode(for: "v")), copy \(Hands.keyCode(for: "c"))")
    }

    /// Feeds made-up events straight to the handler; no event tap is created.
    static func keys() {
        print("Keys")
        let keys = Keys()
        Keys.trusted = { false }
        expect(!keys.start() && !watching(), "macOS isn’t asked for the keys before Accessibility is on")
        var log: [String] = []
        keys.onDown = { log.append("down") }
        keys.onUp = { log.append("up") }
        keys.onCancel = { log.append("cancel") }
        keys.onEscape = { log.append("escape") }
        keys.onFree = { log.append("free") }
        let key = Keys.key, none = CGEventFlags(), held = CGEventFlags(rawValue: key.family.rawValue | key.bit)
        func wait(_ s: Double) { RunLoop.main.run(until: .now + s) }
        func press(_ s: Double) { keys.handle(.flagsChanged, key.code, held, false); wait(s); keys.handle(.flagsChanged, key.code, none, false) }
        func type(_ code: CGKeyCode, _ flags: CGEventFlags = []) { keys.handle(.keyDown, code, flags, false) }
        /// Runs it, waits until nothing more can come, and compares.
        func check(_ what: String, _ wanted: [String], _ body: () -> Void) {
            log = []
            body()
            wait(0.7)
            expect(log == wanted, "\(what): \(log.joined(separator: ", "))")
            keys.drop()
        }
        check("a hold", ["down", "up"]) { press(0.5) }
        check("a shortcut", ["down", "cancel"]) { keys.handle(.flagsChanged, key.code, held, false); type(8, held); keys.handle(.flagsChanged, key.code, none, false) }
        check("with shift it is a shortcut too", []) { keys.handle(.flagsChanged, key.code, held.union(.maskShift), false) }
        check("Escape", ["escape"]) { type(53) }
        check("one tap ends by itself", ["down", "up"]) { press(0.08) }
        check("a tap, then typing", ["down", "cancel"]) { press(0.08); type(0) }
        check("a tap, then a hold", ["down", "up"]) { press(0.08); wait(0.1); press(0.5) }
        check("a tap, then a shortcut", ["down", "cancel"]) { press(0.08); wait(0.1); keys.handle(.flagsChanged, key.code, held, false); type(8, held); keys.handle(.flagsChanged, key.code, none, false) }
        check("two taps and she listens on", ["down", "free"]) { press(0.08); wait(0.12); press(0.08) }
        func free() { press(0.08); wait(0.12); press(0.08); wait(0.3) }
        check("one more ends it", ["down", "free", "up"]) { free(); press(0.08) }
        check("two more end it once", ["down", "free", "up"]) { free(); press(0.08); wait(0.12); press(0.08) }
        check("typing and shortcuts do not", ["down", "free", "up"]) {
            free(); type(0); keys.handle(.flagsChanged, key.code, held, false); type(8, held); keys.handle(.flagsChanged, key.code, none, false); wait(0.1); press(0.08)
        }
        check("Escape does, without a word", ["down", "free", "escape"]) { free(); type(53) }
        check("after that a press is a new one", ["down", "free", "up", "down", "up"]) { free(); press(0.08); wait(0.8); press(0.5) }
        // macOS may call the key up while it is held. Only its own event ends the hold.
        for key in Keys.Key.allCases {
            log = []
            UserDefaults.standard.setVolatileDomain(["dictateKey": key.rawValue], forName: UserDefaults.argumentDomain)
            keys.handle(.flagsChanged, key.code, CGEventFlags(rawValue: key.family.rawValue | key.bit), false)
            RunLoop.main.run(until: .now + 0.7)
            expect(log == ["down"], "\(key) is still held after 0.7 s: " + log.joined(separator: ", "))
            keys.handle(.flagsChanged, key.code, none, false)
            expect(log == ["down", "up"], "\(key) let go")
        }
    }
}

/// Plays a file into Ears in 20 ms chunks as if it were the microphone.
final class FileFeed: @unchecked Sendable {
    private let file: URL, speed: Double
    private let (done, signal) = AsyncStream<Void>.makeStream()
    init(_ file: URL, speed: Double) { (self.file, self.speed) = (file, speed) }

    @Sendable func start(_ sink: @escaping AudioSource.Sink, _ started: @escaping @Sendable (Error?) -> Void) {
        started(nil)
        Thread.detachNewThread { [self] in
            let audio = try! AVAudioFile(forReading: file)
            let chunk = AVAudioFrameCount(audio.processingFormat.sampleRate / 50)
            while audio.framePosition < audio.length {
                let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: chunk)!
                try! audio.read(into: buffer, frameCount: chunk)
                sink(buffer)
                usleep(UInt32(20_000 / speed))
            }
            signal.finish()
        }
    }
    @Sendable func stop(_ stopped: @escaping @Sendable () -> Void) { stopped() }
    func finished() async { for await _ in done {} }
}
