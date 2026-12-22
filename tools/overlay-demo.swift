import AppKit

/// Drives Stage with a fake session: no microphone, no model, no pointer.
@main @MainActor struct Demo {
    static let env = ProcessInfo.processInfo.environment
    static var stage: Stage!
    static var stats: Stats!

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Stage.hiddenFromCapture = env["SHOTS"] == nil
        if env["REDUCE"] != nil { Motion.reduced = true }
        let t = CACurrentMediaTime()
        stage = Stage()
        print(String(format: "Stage built in %.1f ms", (CACurrentMediaTime() - t) * 1000))
        if env["DARK"] != nil { app.appearance = NSAppearance(named: .darkAqua) }
        stats = Stats()
        Task { await play(); stats.report(); exit(0) }
        app.run()
    }

    static func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    static func play() async {
        let screen = NSScreen.main!
        // An app's icons come ready made, so building these is not Stage's time.
        let symbol = NSImage(systemSymbolName: "calendar", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.white]))
        await wait(0.4)
        stats.begin(on: screen)

        stats.time("start") { stage.start() }
        for (i, gap) in [0.2, 0.18, 0.1, 0.67, 0.5].enumerated() {
            await wait(gap)
            shoot("intro\(i)")
        }
        await wait(0.55)
        stage.caption("Hold right \u{2318} and talk", quoted: false)
        await wait(0.9)
        shoot("intro5")
        await wait(0.6)
        shoot("intro6")
        stage.caption(nil)
        await wait(0.5)

        stats.time("icon") { stage.icon = symbol }
        stats.time("listening") { stage.mode = .listening }
        let voice = Task {
            var t = 0.0
            while !Task.isCancelled {
                stage.level = Float(max(0, sin(t * 7) * 0.6 + sin(t * 17) * 0.4))
                t += 0.02
                await wait(0.02)
            }
        }
        let speech = Task {
            for text in ["so", "so tell", "so tell Maria", "So, tell Maria the", "So, tell Maria the build", "So, tell Maria the build is", "So, tell Maria the build is green", "So, tell Maria the build is green and we can ship on Friday."] {
                stats.time("caption") { stage.caption(text) }
                await wait(0.24)
            }
        }
        await wait(0.6)
        shoot("listening")

        await speech.value
        await wait(0.2)
        voice.cancel()
        stage.level = 0
        stats.time("writing") { stage.mode = .writing }
        await wait(0.8)
        shoot("writing")
        stats.time("caption nil") { stage.caption(nil) }
        stats.time("idle") { stage.mode = .idle }
        await wait(1)
        stats.idle()
        await wait(0.6)
        print("windows left on screen:", NSApp.windows.filter(\.isVisible).count)
    }

    static func shoot(_ name: String) {
        guard let dir = env["SHOTS"] else { return }
        for (i, window) in NSApp.windows.filter(\.isVisible).enumerated() {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", "\(dir)/\(name)-\(i).png"]
            try? p.run()
        }
    }
}

/// Main-thread time per run-loop pass (Stage's work plus the Core Animation commit), and late frames.
@MainActor final class Stats: NSObject {
    private var woke = 0.0, busy: [(wall: Double, cpu: Double)] = [], link: CADisplayLink?, last = 0.0, gaps: [Double] = [], period = 0.0
    private var c0: UInt64 = 0, calls: [String: Double] = [:], events: [UInt: Int] = [:]
    private var cpu = 0.0, idleFrom = 0.0

    func time(_ name: String, _ body: () -> Void) {
        let start = CACurrentMediaTime()
        body()
        calls[name] = max(calls[name] ?? 0, CACurrentMediaTime() - start)
    }

    func begin(on screen: NSScreen) {
        NSEvent.addLocalMonitorForEvents(matching: .any) { self.events[$0.type.rawValue, default: 0] += 1; return $0 }
        period = 1 / Double(screen.maximumFramesPerSecond)
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, .max) { _, activity in
            MainActor.assumeIsolated {
                let now = CACurrentMediaTime()
                if activity == .afterWaiting { self.woke = now; self.c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) } else if self.woke > 0 { self.busy.append((now - self.woke, Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - self.c0) / 1e9)); self.woke = 0 }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        link = screen.displayLink(target: self, selector: #selector(tick))
        link!.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: Float(1 / period), preferred: Float(1 / period))
        link!.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        if last > 0 { gaps.append(link.timestamp - last) }
        last = link.timestamp
    }

    func idle() {
        link?.invalidate()
        (cpu, idleFrom) = (Self.cpuTime(), CACurrentMediaTime())
    }

    private static func cpuTime() -> Double { Double(clock()) / Double(CLOCKS_PER_SEC) }

    func report() {
        let used = (Self.cpuTime() - cpu) / (CACurrentMediaTime() - idleFrom) * 100
        let ms = { (x: Double) in String(format: "%.2f ms", x * 1000) }
        // Wall time includes waiting for the window server, which grows when the real pointer is moving.
        for (name, times) in [("wall", busy.map(\.wall).sorted()), ("cpu ", busy.map(\.cpu).sorted())] {
            print("main thread per pass,", name, "median", ms(times[times.count / 2]), " p99", ms(times[times.count * 99 / 100]), " max", ms(times.last!),
                  " over 2 ms:", times.filter { $0 > 0.002 }.count, "of", times.count)
        }
        print("slowest calls:", calls.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key) \(ms($0.value))" }.joined(separator: ", "))
        print("events received:", events.map { "type \($0.key) x\($0.value)" }.joined(separator: ", "))
        print("display callbacks:", gaps.count, " late:", gaps.filter { $0 > period * 1.5 }.count, " worst gap", ms(gaps.max() ?? 0))
        print(String(format: "CPU when idle: %.2f%%", used))
    }
}
