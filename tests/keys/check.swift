import AppKit

/// Holds the talk key for 1.5 s from another process and checks Keys reports the whole hold.
/// Needs Accessibility for the terminal. Quit Kite first, or she will answer too.
@main @MainActor struct KeysCheck {
    static func main() {
        if CommandLine.arguments.count > 2 { return press(CGKeyCode(CommandLine.arguments[1])!, UInt64(CommandLine.arguments[2])!) }
        let keys = Keys()
        guard keys.start() else { print("no Accessibility permission for this terminal"); exit(2) }
        var down = Date.now, held: [Double] = []
        keys.onDown = { down = .now }
        keys.onUp = { held.append(Date.now.timeIntervalSince(down)) }
        keys.onCancel = { print("cancelled: another key was pressed"); exit(2) }
        Task {
            // Never hold a key while someone is typing.
            while CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < 4 { try? await Task.sleep(for: .seconds(0.5)) }
            let key = Keys.key
            let p = Process()
            p.executableURL = Bundle.main.executableURL
            p.arguments = ["\(key.code)", "\(key.family.rawValue | key.bit)"]
            try! p.run()
            try? await Task.sleep(for: .seconds(2.2))
            let ok = held.count == 1 && abs(held[0] - 1.5) < 0.15
            print(ok ? "ok  " : "FAIL", key, "held 1.5 s, reported", held.map { String(format: "%.2f s", $0) })
            if !ok { exit(1) }
            exit(0)
        }
        NSApplication.shared.run()
    }

    /// Runs in the child: Keys ignores events from its own process.
    static func press(_ code: CGKeyCode, _ flags: UInt64) {
        let source = CGEventSource(stateID: .hidSystemState)
        func send(_ flags: UInt64, down: Bool) {
            let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)!
            (e.type, e.flags) = (.flagsChanged, CGEventFlags(rawValue: flags))
            e.post(tap: .cghidEventTap)
        }
        send(flags, down: true)
        usleep(600_000)
        print("  while held: keyState", CGEventSource.keyState(.combinedSessionState, key: code), " flags", String(CGEventSource.flagsState(.combinedSessionState).rawValue, radix: 16))
        usleep(900_000)
        send(0, down: false)
    }
}
