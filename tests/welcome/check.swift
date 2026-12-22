import AppKit

/// Walks through every step of the welcome with pretended permissions, checks the way it goes, and takes pictures.
@main @MainActor enum Demo {
    static var allowed: Set<Permissions> = [], titles = false, refused = false, cleared = 0, opened: [Permissions] = [], asked: [Permissions] = []
    static var settings: CGRect?, room = CGRect.zero, away = false, bad = 0
    static let folder = CommandLine.arguments[1]
    static let far = CGPoint(x: -9000, y: -9000)            // nobody sees this
    static let store = UserDefaults(suiteName: "kite-welcome-demo")!

    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if ProcessInfo.processInfo.environment["REDUCE"] != nil { Motion.reduced = true }
        Welcome.offScreen = true
        Sound.muted = true
        Welcome.store = store
        Welcome.has = { allowed.contains($0) }
        Welcome.seesTitles = { titles }
        Welcome.request = { p in asked.append(p); try? await Task.sleep(for: .seconds(0.3)); allowed.insert(p) }
        Welcome.refused = { refused }
        Welcome.clearEntry = { cleared += 1; refused = false }
        Welcome.canAsk = { !asked.contains(.microphone) }
        Welcome.openSettings = { opened.append($0) }
        Guide.settingsFrame = { settings }
        Guide.room = { _ in room }
        Guide.elsewhere = { away }
        if FileManager.default.fileExists(atPath: "/Applications/Kite.app") { GuideCard.app = URL(filePath: "/Applications/Kite.app") }
        Task {
            for dark in [false, true] {
                app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                await play(dark ? "dark" : "light")
            }
            await guides()
            store.removePersistentDomain(forName: "kite-welcome-demo")
            print(bad == 0 ? "All good" : "\(bad) wrong")
            exit(bad == 0 ? 0 : 1)
        }
        app.run()
    }

    static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    static func check(_ ok: Bool, _ what: String) { bad += ok ? 0 : 1; print(ok ? "  ok   " : "  WRONG", what) }
    static func reset() { store.removePersistentDomain(forName: "kite-welcome-demo"); (allowed, titles, opened, asked, settings, away) = ([], false, [], [], nil, false) }
    static func make(_ done: @escaping () -> Void = {}) -> Welcome {
        let w = Welcome(onDone: done)
        w.window.setFrameOrigin(far)
        return w
    }
    static func press(_ w: Welcome) { (w.window.defaultButtonCell?.controlView as? NSButton)?.performClick(nil) }

    static func play(_ look: String) async {
        reset()
        room = CGRect(x: far.x, y: far.y, width: 1280, height: 800 - 25 - 60)
        var done = false
        check(Welcome.needed, "a new Mac needs the welcome")
        var w = make { done = true }
        let began = CACurrentMediaTime()
        w.show()
        print("       opened in \(Int((CACurrentMediaTime() - began) * 1000)) ms")
        await wait(3.2)
        await save(w.window, "\(look)-1-hello")
        press(w)
        w.progress = 0.12
        await wait(1.5)
        check(w.step == .microphone, "then the microphone")
        await save(w.window, "\(look)-2-microphone")
        press(w)
        await wait(1.0)
        check(asked == [.microphone], "asked once")
        await save(w.window, "\(look)-2-microphone-thanks")
        await wait(2.0)
        check(w.step == .accessibility, "then Accessibility")
        w.progress = 0.31
        await wait(1.6)
        await save(w.window, "\(look)-3-accessibility")
        press(w)
        settings = CGRect(x: far.x + 282, y: far.y + 90, width: 715, height: 560)
        await wait(2.0)
        check(w.guide?.panel.isVisible == true && !w.window.isVisible, "the guide is beside Settings, the window is away")
        await scene(w.guide!, "\(look)-3-guide-1280x800")
        away = true
        await wait(0.3)
        check(w.guide?.panel.isVisible == false, "the guide leaves when they go elsewhere")
        away = false
        settings!.origin.x -= 200
        await wait(1)
        let gap = w.guide!.panel.frame.minX + GuideCard.margin - settings!.maxX
        check(gap > 0 && gap < 12, "the guide follows, \(Int(gap)) points away")
        settings = nil
        await wait(1.2)
        check(w.guide == nil && w.window.isVisible, "Settings closed: back to the window")
        press(w)
        settings = CGRect(x: far.x + 282, y: far.y + 90, width: 715, height: 560)
        await wait(1)
        allowed.insert(.accessibility)
        await wait(1.0)
        await scene(w.guide!, "\(look)-3-guide-thanks")
        await wait(3.2)
        check(w.step == .screen && w.window.isVisible, "then Screen Recording")
        settings = nil  // Welcome hides the real one
        await wait(1.2)
        await save(w.window, "\(look)-4-screen")
        press(w)
        settings = CGRect(x: far.x + 282, y: far.y + 90, width: 715, height: 560)
        await wait(1)
        settings = nil
        await wait(1.6)
        await save(w.window, "\(look)-4-screen-again")
        w.go(to: .screen)
        press(w)
        settings = CGRect(x: far.x + 282, y: far.y + 90, width: 715, height: 560)
        await wait(1)
        titles = true
        await wait(1.2)
        await scene(w.guide!, "\(look)-4-guide-restart")
        // The restart: a new Welcome, with the permission now visible.
        w.window.close()
        w.window.orderOut(nil)
        settings = nil
        allowed.insert(.screen)
        w = make { done = true }
        w.show()
        w.progress = 0.62
        check(w.step == .key, "after the restart it goes on with the key")
        await wait(1.8)
        w.pressed(54, 0x10)
        await wait(0.2)
        await save(w.window, "\(look)-5-key")
        w.pressed(54, 0)
        press(w)
        await wait(1.2)
        await save(w.window, "\(look)-6-waiting")
        w.ready = true
        await wait(0.4)
        w.pressed(54, 0x10)
        w.level = 0.5
        await wait(0.6)
        await save(w.window, "\(look)-6-talking")
        w.pressed(54, 0)
        w.heard("")
        check(find(NSTextView.self, w.window.contentView!)?.isEditable == true, "nothing understood: try again")
        w.heard("Let’s have lunch on Thursday at noon.")
        check(find(NSTextView.self, w.window.contentView!)?.isEditable == true, "the field still takes the paste that is on its way")
        find(NSTextView.self, w.window.contentView!)?.insertText("Let’s have lunch on Thursday at noon.", replacementRange: NSRange(location: 0, length: 0))
        await wait(0.45)
        await save(w.window, "\(look)-6-landed")
        await wait(1)
        press(w)
        await wait(0.3)
        check(done && !Welcome.needed, "done, and not needed again")
        allowed.remove(.accessibility)
        check(Welcome.needed, "a permission taken away brings it back")
        done = false
        w = make { done = true }
        w.show()
        check(w.step == .accessibility, "to just that step")
        await wait(0.8)
        await save(w.window, "\(look)-7-repair")
        allowed.insert(.accessibility)
        await wait(2.2)
        check(done, "and then it is done")

        // Everything is on, but macOS hides the key.
        refused = true
        check(Welcome.needed, "a hidden key brings it back")
        w = make()
        w.show()
        await wait(0.8)
        check(w.step == .accessibility, "to the page that clears it")
        await save(w.window, "\(look)-8-hidden-key")
        press(w)
        await wait(0.3)
        check(cleared == 1, "one press clears it")
        check(!Welcome.needed, "and nothing is missing any more")
        w.window.close()
        store.removeObject(forKey: "welcomed")
        w = make()
        w.show()
        w.go(to: .key)
        refused = true
        await wait(0.8)
        check(w.step == .accessibility, "noticed later on, the setup goes back to it instead of finishing")
        w.window.close()
        (refused, cleared) = (false, 0)
    }

    /// The other kinds of guide, and Settings in awkward places.
    static func guides() async {
        reset()
        let whole = CGRect(x: far.x, y: far.y, width: 1280, height: 715)
        let cases: [(String, Permissions, Int, Int, CGRect, Bool)] = [
            ("guide-microphone", .microphone, 26, 3, CGRect(x: 40, y: 90, width: 715, height: 560), false),
            ("guide-macos-27.3", .accessibility, 27, 3, CGRect(x: 40, y: 60, width: 715, height: 600), false),
            ("guide-macos-27.3-dark", .accessibility, 27, 3, CGRect(x: 520, y: 60, width: 715, height: 600), true),
            ("guide-no-room", .accessibility, 26, 3, CGRect(x: 100, y: 40, width: 1080, height: 660), false),
        ]
        for (name, p, major, minor, frame, dark) in cases {
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            Permissions.system = .init(majorVersion: major, minorVersion: minor, patchVersion: 0)
            room = whole
            settings = frame.offsetBy(dx: far.x, dy: far.y)
            let guide = Guide(p), driver = Driver(guide)
            await wait(2.1)
            await scene(guide, name)
            check(whole.insetBy(dx: -30, dy: -30).contains(guide.panel.frame), "\(name): inside the screen")
            driver.stop()
            guide.close()
        }
    }

    @MainActor final class Driver: NSObject {
        let guide: Guide
        private var link: CADisplayLink?, last = CACurrentMediaTime()
        init(_ guide: Guide) {
            self.guide = guide
            super.init()
            link = NSScreen.main?.displayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }
        @objc func tick() { let now = CACurrentMediaTime(); guide.step(now, now - last); last = now }
        func stop() { link?.invalidate() }
    }

    static func find<T: NSView>(_: T.Type, _ view: NSView) -> T? {
        view as? T ?? view.subviews.lazy.compactMap { find(T.self, $0) }.first
    }

    // MARK: Pictures

    static func picture(_ window: NSWindow) async -> CGImage? {
        // screencapture sees only windows that touch a screen, one point is enough, and not the guide's kind of panel:
        // a plain window holds the view meanwhile.
        let holder = NSWindow(contentRect: window.frame, styleMask: window.styleMask.contains(.titled) ? window.styleMask : .borderless, backing: .buffered, defer: false)
        holder.isReleasedWhenClosed = false
        (holder.titlebarAppearsTransparent, holder.titleVisibility) = (true, .hidden)
        (holder.isOpaque, holder.backgroundColor, holder.hasShadow) = (window.isOpaque, window.backgroundColor, false)
        let shot = window is NSPanel ? holder : window, view = window.contentView, home = window.frame.origin
        if shot === holder { window.contentView = NSView(); holder.contentView = view }
        shot.setFrameOrigin(CGPoint(x: (NSScreen.screens.map(\.frame.minX).min() ?? 0) - window.frame.width + 1, y: 40))
        shot.orderFrontRegardless()
        await wait(0.2)
        defer {
            if shot === holder { holder.contentView = NSView(); window.contentView = view; holder.orderOut(nil) } else { window.setFrameOrigin(home) }
        }
        let file = NSTemporaryDirectory() + "kite-demo-\(getpid()).png", p = Process()
        p.executableURL = URL(filePath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l", "\(shot.windowNumber)", file]
        try? p.run()
        p.waitUntilExit()
        defer { try? FileManager.default.removeItem(atPath: file) }
        return NSImage(contentsOfFile: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
    static func write(_ image: CGImage, _ name: String) {
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(filePath: "\(folder)/\(name).png"))
    }
    static func save(_ window: NSWindow, _ name: String) async {
        guard let image = await picture(window) else { return check(false, "picture of \(name)") }
        write(image, name)
    }

    /// The guide in its place on a drawn 1280 x 800 desktop, beside a drawn Settings window.
    static func scene(_ guide: Guide, _ name: String) async {
        guard let image = await picture(guide.panel), let s = settings else { return check(false, "picture of \(name)") }
        let c = CGContext(data: nil, width: 2560, height: 1600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: 2, y: 2)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let g = { (light: CGFloat, night: CGFloat) in NSColor(white: dark ? night : light, alpha: 1) }
        NSGradient(starting: NSColor(srgbRed: 0.35, green: 0.45, blue: 0.62, alpha: 1), ending: NSColor(srgbRed: 0.70, green: 0.62, blue: 0.70, alpha: 1))?.draw(in: CGRect(x: 0, y: 0, width: 1280, height: 800), angle: 70)
        g(0.9, 0.15).setFill(); CGRect(x: 0, y: 775, width: 1280, height: 25).fill()
        // The Dock is 60 high; `room` begins above it.
        let up = CGPoint(x: -far.x, y: -far.y + 60), r = s.offsetBy(dx: up.x, dy: up.y)
        g(0.97, 0.14).setFill(); NSBezierPath(roundedRect: r, xRadius: 16, yRadius: 16).fill()
        g(0.92, 0.18).setFill(); NSBezierPath(roundedRect: CGRect(x: r.minX + 8, y: r.minY + 8, width: 210, height: r.height - 16), xRadius: 12, yRadius: 12).fill()
        let text = { (t: String, size: CGFloat, x: CGFloat, y: CGFloat) in (t as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: g(0.1, 0.92)]) }
        text(guide.permission.pane, 15, r.minX + 240, r.maxY - 40)
        for i in 0..<9 { text(["Wi-Fi", "Bluetooth", "Network", "Battery", "General", "Appearance", "Displays", "Sound", "Privacy & Security"][i], 12, r.minX + 30, r.maxY - 90 - CGFloat(i) * 28) }
        for (i, app) in ["Notes Helper", "Paper", "Window Tidy", "Zebra"].enumerated() {
            let row = CGRect(x: r.minX + 240, y: r.maxY - 130 - CGFloat(i) * 46, width: r.width - 262, height: 40)
            g(1, 0.22).setFill(); NSBezierPath(roundedRect: row, xRadius: 8, yRadius: 8).fill()
            text(app, 13, row.minX + 44, row.midY - 8)
            NSColor.systemGray.setFill(); NSBezierPath(roundedRect: CGRect(x: row.minX + 10, y: row.midY - 12, width: 24, height: 24), xRadius: 6, yRadius: 6).fill()
            (i == 1 ? NSColor.systemGray : .systemBlue).setFill(); NSBezierPath(roundedRect: CGRect(x: row.maxX - 48, y: row.midY - 10, width: 36, height: 20), xRadius: 10, yRadius: 10).fill()
        }
        text("+   −", 16, r.minX + 246, r.maxY - 304)
        let f = guide.panel.frame.offsetBy(dx: up.x, dy: up.y)
        c.draw(image, in: f)
        write(c.makeImage()!, name)
    }
}
