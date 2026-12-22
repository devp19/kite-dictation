import AppKit

/// See context-check.sh.
@main @MainActor struct Check {
    static var failures = 0
    static func expect(_ ok: Bool, _ what: String) { print(ok ? "  ok   " : "  FAIL ", what); if !ok { failures += 1 } }

    static func main() async throws {
        if let i = CommandLine.arguments.firstIndex(of: "--window") { return show(CommandLine.arguments[i + 1]) }
        _ = NSApplication.shared    // capturing needs it
        pick()
        for kind in ["text", "secret", "long"] { try await window(kind) }
        if CommandLine.arguments.contains("--apps") { await apps() }
        print(failures == 0 ? "All good" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func pick() {
        print("Which words are names")
        for (line, wanted) in [
            ("Ask Grok Bot about the launch, or Priya.", ["Grok Bot", "Grok", "Bot", "Priya"]),
            ("Save Draft", []),
            ("Open the window before you leave", []),
            ("the weights are on Hugging Face now", ["Hugging Face"]),
            ("call getUserById in Next.js with max_tokens, says @devin_k", ["getUserById", "Next.js", "max_tokens", "devin_k"]),
            ("we restart nginx and run kubectl on it when the build is done and all of us are home", ["nginx", "kubectl"]),
            ("sk-a8F3kd92Lx01pQz7 lives at https://example.com/x9 since 12:30, write to ana@example.com", []),
            ("Der Hund läuft heute schnell über die Straße und bellt", ["Hund", "Straße", "Der Hund"]),
            ("Siobhan’s notes on Visual Studio Code and iPhone", ["Siobhan", "iPhone"]),
        ] {
            let got = Context.pick([line])
            expect(Set(got).isSuperset(of: wanted) && (wanted.isEmpty ? got.isEmpty : got.count <= wanted.count + 1), "\(got)")
        }
    }

    static func window(_ kind: String) async throws {
        print("A window of another process: \(kind)")
        let child = Process()
        child.executableURL = Bundle.main.executableURL
        child.arguments = ["--window", kind]
        try child.run()
        defer { child.terminate() }
        try await Task.sleep(for: .seconds(1))
        guard isUnseen(child.processIdentifier) else { return expect(false, "skipped: macOS did not keep the window off screen") }
        for _ in 0..<2 {
            let start = ContinuousClock.now
            let got = await Context.terms(in: child.processIdentifier, called: nil, own: ["Zyntro"])
            print("    \(got.count) terms in \(ms(start)) ms: \(got.prefix(12))")
            expect(got.first == "Zyntro", "the user's own words come first")
            switch kind {
            case "text": expect(got.contains("Grok Bot") && got.contains("Supabase") && got.contains("Wojciech"), "title, label and text field are read")
            case "secret": expect(!got.contains("Hunterpass"), "a password is not")
            default: expect(got.contains("Kubernetes") && !got.contains("Farawayword"), "of a long text only what shows")
            }
        }
    }

    /// The window is shown, but transparent and with no part of it on any screen. (AppKit also keeps a helper window it never shows.)
    static func isUnseen(_ pid: pid_t) -> Bool {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let mine = all.filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 }
        return !mine.isEmpty && mine.allSatisfy { w in
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return false }
            let frame = CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
            return w[kCGWindowAlpha as String] as? Double == 0 && !NSScreen.screens.contains { $0.frame.intersects(frame) }
        }
    }

    static func ms(_ start: ContinuousClock.Instant) -> Int { Int((ContinuousClock.now - start) / .milliseconds(1)) }

    static func apps() async {
        print("Open apps")
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !Context.secret.contains(app.bundleIdentifier ?? "") {
            var line = "    \(app.bundleIdentifier ?? "?"):"
            for limit in [80, 150, 150, 400] {
                let start = ContinuousClock.now
                let got = await Context.terms(in: app.processIdentifier, called: nil, within: .milliseconds(limit), wake: false)
                line += "  \(got.count) terms in \(ms(start)) ms (limit \(limit))"
            }
            print(line)
        }
    }

    /// Transparent, far off screen, behind everything, never active, gone when the check is.
    static func show(_ kind: String) {
        // Borderless: macOS moves a window with a title bar back on screen, whatever constrainFrameRect says.
        final class Free: NSWindow {
            override func constrainFrameRect(_ r: NSRect, to: NSScreen?) -> NSRect { r }
            override var canBecomeKey: Bool { true }
            override var canBecomeMain: Bool { true }
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        let w = Free(contentRect: NSRect(x: -9000, y: -9000, width: 500, height: 400), styleMask: [], backing: .buffered, defer: false)
        w.alphaValue = 0            // before it is ever shown
        w.ignoresMouseEvents = true
        w.title = "Grok Bot"
        let label = NSTextField(labelWithString: "The Supabase project is paused")
        label.frame = NSRect(x: 10, y: 360, width: 400, height: 20)
        let field: NSView
        switch kind {
        case "text": field = NSTextField(string: "Wojciech merged it")
        case "secret": let f = NSSecureTextField(); f.stringValue = "Hunterpass"; field = f
        default:
            let scroll = NSScrollView(), text = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
            text.string = "We run it on Kubernetes now\n" + String(repeating: "and then nothing much happened for a while\n", count: 20_000) + "Farawayword"
            text.setSelectedRange(NSRange())
            text.isVerticallyResizable = true
            scroll.documentView = text
            field = scroll
        }
        field.frame = NSRect(x: 10, y: 20, width: 400, height: kind == "long" ? 200 : 24)
        w.contentView!.addSubview(label)
        w.contentView!.addSubview(field)
        w.orderBack(nil)
        if kind != "long" { w.makeFirstResponder(field) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(0) }
        NSApplication.shared.run()
    }
}
