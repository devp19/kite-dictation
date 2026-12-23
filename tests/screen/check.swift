import AppKit
@preconcurrency import ApplicationServices

/// See context-check.sh.
@main @MainActor struct Check {
    static var failures = 0
    static func expect(_ ok: Bool, _ what: String) { print(ok ? "  ok   " : "  FAIL ", what); if !ok { failures += 1 } }

    static func main() async throws {
        if let i = CommandLine.arguments.firstIndex(of: "--window") { return show(CommandLine.arguments[i + 1]) }
        _ = NSApplication.shared    // capturing needs it
        pick()
        covered()
        for kind in ["text", "secret", "long"] { try await window(kind) }
        try await letter()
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

    static func covered() {
        print("Which windows can be seen")
        let left = CGRect(x: 0, y: 0, width: 800, height: 900), right = CGRect(x: 800, y: 0, width: 700, height: 900), all = CGRect(x: 0, y: 0, width: 1500, height: 900)
        expect(Context.visible([(1, left), (2, right), (3, all)]) == [1, 2], "side by side, and not the one behind")
        expect(Context.visible([(1, all), (2, left)]) == [1], "nothing behind a big one")
        expect(Context.visible([(1, CGRect(x: 500, y: 300, width: 500, height: 300)), (2, all), (3, CGRect(x: 0, y: 0, width: 90, height: 30))]) == [1, 2], "one around a small one")
    }

    /// A text field with the cursor in the middle of a sentence, where a name is put right after some seconds.
    static func letter() async throws {
        print("A letter in another process")
        let child = Process()
        child.executableURL = Bundle.main.executableURL
        child.arguments = ["--window", "letter"]
        try child.run()
        defer { child.terminate() }
        try await Task.sleep(for: .seconds(1))
        guard isUnseen(child.processIdentifier) else { return expect(false, "skipped: macOS did not keep the window off screen") }
        var focus: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(child.processIdentifier), kAXFocusedUIElementAttribute as CFString, &focus)
        guard let focus, CFGetTypeID(focus) == AXUIElementGetTypeID() else { return expect(false, "finds the field") }
        let field = focus as! AXUIElement, start = ContinuousClock.now, around = Hands.around(field)
        expect(around?.before == "Hi! 👋🏽\nCan you ask " && around?.after == " about it?", "reads around the cursor in \(ms(start)) ms: \(around.map { "\($0)" } ?? "nothing")")
        var learned: [String] = []
        let watching = Task { @MainActor in await Hands.watch(field, "Can you ask Shivon about it?") { learned += $0 } }
        for _ in 0..<80 where learned.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        expect(learned == ["Siobhán"], "learns the name that was put right: \(learned)")
        let stop = ContinuousClock.now
        watching.cancel()
        await watching.value
        expect(ms(stop) < 100 && learned.count == 1, "stops at once when they dictate on")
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
            let many = await Context.terms(in: child.processIdentifier, called: nil, own: (0..<120).map { "Own \($0)" })
            expect(kind == "secret" || many.count > 120 && many.firstIndex(of: "Grok Bot").map { $0 < 60 } == true, "and many of them leave room for the screen")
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
            var focus: CFTypeRef?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute as CFString, &focus)
            if let focus, CFGetTypeID(focus) == AXUIElementGetTypeID() {
                line += Hands.around(focus as! AXUIElement).map { "  cursor: \($0.before.count) characters before, \($0.after.count) after" } ?? "  no cursor"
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
        case "letter":
            let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 60)), start = "Hi! 👋🏽\nCan you ask ", whole = start + " about it?"
            text.string = whole
            text.setSelectedRange(NSRange(location: (start as NSString).length, length: 0))
            for (after, name) in [(2.0, "Shivon"), (4.0, "Sio"), (5.0, "Siobhán")] {
                DispatchQueue.main.asyncAfter(deadline: .now() + after) { text.string = start + name + " about it?" }
            }
            field = text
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
