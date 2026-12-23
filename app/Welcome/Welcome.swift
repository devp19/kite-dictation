import AVFoundation
import AppKit

/// The first minute with Kite: a few steps from opening her to the first dictated sentence.
/// Later it comes back only for a permission that went missing.
@MainActor final class Welcome: NSObject, NSWindowDelegate {
    enum Step: String, CaseIterable {
        case hello, microphone, accessibility, screen, key, trial
        var permission: Permissions? {
            switch self { case .microphone: .microphone; case .accessibility: .accessibility; case .screen: .screen; default: nil }
        }
        var index: Int { Self.allCases.firstIndex(of: self)! }
    }

    /// The demo replaces these; it must never ask macOS for anything.
    static var has: (Permissions) -> Bool = { $0.granted }
    static var seesTitles: () -> Bool = { Permissions.seesTitles }
    static var request: (Permissions) async -> Void = { await $0.request() }
    /// macOS puts its question about the microphone only once.
    static var canAsk: () -> Bool = { AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined }
    static var openSettings: (Permissions) -> Void = { $0.openSettings() }
    /// An entry an older Kite left under Input Monitoring hides the keys, even with Accessibility on.
    static var refused: () -> Bool = { Keys.refused }
    static var clearEntry: () -> Void = {
        let reset = try? Process.run(URL(filePath: "/usr/bin/tccutil"), arguments: ["reset", "ListenEvent", Bundle.main.bundleIdentifier!])
        reset?.waitUntilExit()
    }
    static var store = UserDefaults.standard
    static var offScreen = false

    static var needed: Bool { !finished || lacks(.microphone) || lacks(.accessibility) }
    private static func lacks(_ p: Permissions) -> Bool { !has(p) || p == .accessibility && refused() }

    /// How far the model's download is, 0...1. Nil before it starts.
    var progress: Double? { didSet { refreshDownload() } }
    /// Kite can take dictation now.
    var ready = false { didSet { if ready != oldValue { refreshDownload(); refreshTrial() } } }
    /// Why the download stopped, in a few words. Nil while all is well.
    var problem: String? { didSet { refreshDownload(); refreshTrial() } }

    let window: NSWindow
    private(set) var step = Step.hello
    private(set) var guide: Guide?
    private let scene = Scene()
    private var page: Page!
    private let onDone: () -> Void
    private var single = false                // only one permission to repair
    private var moving = false                // a step is done and the next is about to come
    private var landed = false
    private var link: CADisplayLink?, last: CFTimeInterval = 0, checked: CFTimeInterval = 0
    private var keys: Any?
    private var titlesBefore = false

    /// The key they hold to talk; `Keys.key` reads the same.
    static var key: Keys.Key { store.string(forKey: "dictateKey").flatMap(Keys.Key.init) ?? .rightCommand }
    private static var finished: Bool { get { store.bool(forKey: "welcomed") } set { store.set(newValue, forKey: "welcomed") } }
    /// Where to go on after a restart.
    private static var saved: Step? {
        get { store.string(forKey: "welcomeStep").flatMap(Step.init) }
        set { store.set(newValue?.rawValue, forKey: "welcomeStep") }
    }

    init(onDone: @escaping () -> Void) {
        self.onDone = onDone
        window = Window(contentRect: CGRect(origin: .zero, size: Scene.size), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "Welcome to Kite"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = scene
        window.delegate = self
    }

    // MARK: Coming and going

    /// Opens at the first thing still to do, or at one permission.
    func show(_ permission: Permissions? = nil) {
        if window.isVisible || guide != nil, permission == nil { return front() }
        single = permission != nil || Self.finished
        let first = Step.allCases.first { step in
            if let permission { return step.permission == permission }
            if let p = step.permission, p != .screen { return Self.lacks(p) }
            return !Self.finished && wants(step) && step.index >= (Self.saved?.index ?? 0)
        }
        guard let first else { return finish() }
        if !Self.offScreen {
            NSApp.setActivationPolicy(.regular)  // she can be found in the Dock while she needs something
            window.center()
        }
        let cameBack = Self.saved == .screen && Self.has(.screen)
        go(to: first, sliding: false)
        front()
        start()
        if first == .hello { scene.cloud.arrive() } else if cameBack { cheer("I can see now. Thank you!") }
    }

    private func front() {
        guard guide == nil else { return Self.openSettings(guide!.permission) }
        window.orderFrontRegardless()
        if !Self.offScreen { NSApp.activate(); window.makeKeyAndOrderFront(nil) }
    }

    private func wants(_ step: Step) -> Bool { step.permission.map(Self.lacks) ?? true }

    private func next() {
        moving = false
        if step == .trial { return finish() }
        let rest = Step.allCases.dropFirst(step.index + 1)
        let missing = [Step.microphone, .accessibility].first { Self.lacks($0.permission!) }
        guard let to = missing ?? (single ? nil : rest.first(where: wants)) else { return finish() }
        go(to: to)
    }

    private func finish() {
        if !single { Self.finished = true; Self.saved = nil }
        stop()
        window.orderOut(nil)
        if !Self.offScreen { NSApp.setActivationPolicy(.accessory) }
        onDone()
    }

    /// Closed half way: everything is remembered and `show` goes on from there.
    func windowWillClose(_: Notification) {
        stop()
        if !Self.offScreen { NSApp.setActivationPolicy(.accessory) }
    }

    private func start() {
        guard link == nil else { return }
        last = 0
        link = NSScreen.main?.displayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
        keys = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let code = event.keyCode, flags = UInt64(event.modifierFlags.rawValue)
            MainActor.assumeIsolated { self?.pressed(code, flags) }
            return event
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        keys.map(NSEvent.removeMonitor)
        keys = nil
        guide?.close()
        guide = nil
    }

    // MARK: Steps

    func go(to step: Step, sliding: Bool = true) {
        self.step = step
        (moving, restarting) = (false, false)
        clearing = step == .accessibility && Self.has(.accessibility) && Self.refused()
        if !single { Self.saved = step }
        let place = step.permission?.pane ?? ""
        page = switch step {
        case .hello where Self.misplaced:
            Page("Hi, I’m Kite", "First drag me into your Applications folder,\nthen open me from there.", action: "Show me the folder")
        case .hello:
            Page("Hi, I’m Kite", "Hold a key, talk, let go.\nYour words land where your cursor is, neat and tidy.", action: "Let’s go")
        case .microphone:
            Page("May I hear you?", "I listen only when you ask me to, with a key.\nWhat you say never leaves this Mac.", Figure(.voice), action: "Turn on the microphone")
        case .accessibility where clearing:
            Page("One thing in the way", "An older Kite left an entry in macOS that hides your key from me.\nI’ll clear it, restart and come right back.", Figure(.typing), action: "Clear it and restart")
        case .accessibility:
            Page("Let me type for you", "This lets me notice your key and put words at your cursor.\nmacOS calls it \(place).", Figure(.typing), action: "Show me where")
        case .screen:
            Page("Shall I spell names right?", "If I can see your screen, I write names the way they are written there. The picture never leaves this Mac.",
                 Figure(.names), action: "Show me where", other: "Not now")
        case .key:
            Page("Pick your key", keyNote, KeyRow { [weak self] in self?.choose($0) }, action: "This one")
        case .trial:
            Page("Now you", "", Trial(), action: "Start using Kite", other: "I’ll try later")
        }
        page.primary.pressed = { [weak self] in self?.act() }
        page.secondary.pressed = { [weak self] in self?.next() }
        scene.show(page, at: step.index, of: single ? 0 : Step.allCases.count, big: step == .hello, small: step == .trial, sliding: sliding)
        landed = false
        if step == .key { choose(Self.key) }
        refreshDownload()
        refreshTrial()
        say(page.title.stringValue + ". " + page.text.stringValue)
    }

    /// Opened from the disk image or a folder macOS keeps apart: permissions given here would not last.
    static var misplaced: Bool { ["/Volumes/", "/AppTranslocation/"].contains { Bundle.main.bundlePath.contains($0) } }

    private func act() {
        if step == .hello, Self.misplaced {
            NSWorkspace.shared.open(URL(filePath: "/Applications"))
            return NSApp.terminate(nil)
        }
        if clearing {
            Self.clearEntry()
            return restart()
        }
        guard !moving, let permission = step.permission else { return next() }
        guard permission == .microphone, Self.canAsk() else { return restarting ? restart() : lead(to: permission) }
        page.text.stringValue = "macOS asks now.\nClick Allow, and I’m all ears."
        Task {
            await Self.request(.microphone)
            guard step == .microphone, !Self.has(.microphone) else { return }
            page.text.stringValue = "I can’t hear you yet.\nYou can still switch me on in System Settings."
            page.primary.title = "Show me where"
        }
    }
    /// They may have switched on Screen Recording without us noticing: offer the restart instead.
    private var restarting = false
    private var clearing = false

    /// Settings opens and a small Kite floats beside it.
    private func lead(to permission: Permissions) {
        titlesBefore = Self.seesTitles()
        guide = Guide(permission)
        guide?.onAppear = { [weak self] in self?.window.orderOut(nil) }
        guide?.onLeave = { [weak self] in
            guard let self else { return }
            guide = nil
            front()
            guard permission == .screen, !Self.has(.screen) else { return }
            restarting = true
            page.text.stringValue = "Did you switch me on? Then I need one quick restart before I can see. I’ll come back right here."
            page.primary.title = "Restart Kite"
        }
        guide?.onRestart = { [weak self] in self?.restart() }
        Self.openSettings(permission)
    }

    /// Looks quietly whether something was switched on.
    private func check() {
        if !clearing, !moving, step.index >= Step.accessibility.index, Self.has(.accessibility), Self.refused() {
            if guide != nil {
                guide?.close()
                guide = nil
                if !Self.offScreen { Guide.settingsApp?.hide() }
                front()
            }
            return go(to: .accessibility)
        }
        guard !clearing, !moving, let permission = step.permission else { return }
        if Self.has(permission) {
            moving = true
            let wait = guide?.celebrate() ?? 0
            Task {
                try? await Task.sleep(for: .seconds(wait))
                if guide != nil {
                    guide?.close()
                    guide = nil
                    if !Self.offScreen { Guide.settingsApp?.hide() }
                    front()
                }
                if step == .microphone { page.text.stringValue = "I can hear you now." }
                cheer("Thank you!")
                try? await Task.sleep(for: .seconds(1.1))
                if moving { next() }
            }
        } else if permission == .screen, let guide, !guide.wantsRestart, !titlesBefore, Self.seesTitles() {
            guide.wantsRestart = true
        }
    }

    private func cheer(_ words: String) {
        scene.cheer()
        if step.permission != nil { page.primary.done(words) }
        say(words)
    }

    /// The new Kite starts once this one is gone, and goes on at the same step.
    private func restart() {
        if !Self.offScreen { Self.relaunch() }
    }

    static func relaunch() {
        let p = Process()
        p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 $0 2>/dev/null; do sleep 0.1; done; exec open \"$1\"", "\(getpid())", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    // MARK: The key

    private var keyNote: String { "Press the one you like. I listen while you hold it." }

    private func choose(_ key: Keys.Key) {
        Self.store.set(key.rawValue, forKey: "dictateKey")
        (page.middle as? KeyRow)?.chosen = key
        page.text.stringValue = key == .fn ? "If this key opens emoji, set it to Do Nothing in Settings, Keyboard." : keyNote
    }

    func pressed(_ code: UInt16, _ flags: UInt64) {
        guard let key = Keys.Key.allCases.first(where: { $0.code == code }) else { return }
        let down = flags & key.bit != 0
        if step == .key, let row = page.middle as? KeyRow {
            row.held = down ? key : nil
            if down { choose(key); scene.cloud.nudge() }
        }
        if step == .trial, ready, !landed, key == Self.key {
            (page.middle as? Trial)?.listening = down
            scene.cloud.listening = down
        }
    }

    // MARK: The first sentence

    /// Call after `Hands.insert`. Empty when nothing was understood.
    func heard(_ text: String) {
        guard step == .trial, !landed, let trial = page.middle as? Trial else { return }
        (trial.listening, scene.cloud.listening) = (false, false)
        guard !text.isEmpty else {
            page.text.stringValue = "I didn’t catch that. Hold \(keyName) until you have finished talking."
            return
        }
        landed = true
        Task {
            // The paste is still on its way when `insert` returns.
            for _ in 0..<16 where trial.field.string.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
            if trial.field.string.isEmpty { trial.field.string = text }
            if page.middle === trial { celebrate(trial) }
        }
    }

    private func celebrate(_ trial: Trial) {
        trial.landed = true
        page.title.stringValue = "You did it!"
        page.text.stringValue = "This works wherever you can type.\nFor longer thoughts, tap \(keyName) twice, and once when you’re done."
        page.primary.isHidden = false
        page.secondary.isHidden = true
        scene.cheer(big: true)
        say("You did it! " + page.text.stringValue)
    }

    /// Voice level while they talk, 0...1, so that she bounces along. Optional.
    var level: Float = 0 { didSet { scene.cloud.level = CGFloat(level) } }

    private var keyName: String { KeyCap.name(Self.key) }

    private func refreshTrial() {
        guard step == .trial, !landed, let page, let trial = page.middle as? Trial else { return }
        page.primary.isHidden = true
        trial.waiting = ready ? nil : (progress ?? 0)
        page.text.stringValue = ready ? "Hold \(keyName), read this out loud, then let go."
            : problem ?? "One moment. I’m still fetching my language model."
        if ready, !Self.offScreen { window.makeFirstResponder(trial.field) }
    }

    private func refreshDownload() {
        scene.download(progress, ready: ready, problem: problem)
        if step == .trial, !ready { (page?.middle as? Trial)?.waiting = progress ?? 0 }
    }

    // MARK: Time

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime(), dt = last == 0 ? 1 / 60 : min(now - last, 0.05)
        last = now
        if window.isVisible { scene.step(now, dt) }
        guide?.step(now, dt)
        if now - checked > 0.4 { checked = now; check() }
    }

    private func say(_ words: String) {
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// An app without an Edit menu does not paste by itself, and Kite types by pasting.
    private final class Window: NSWindow {
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if super.performKeyEquivalent(with: event) { return true }
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return false }
            let action: Selector? = switch event.charactersIgnoringModifiers {
            case "v": #selector(NSText.paste)
            case "c": #selector(NSText.copy(_:))
            case "x": #selector(NSText.cut)
            case "a": #selector(NSText.selectAll)
            case "q": #selector(NSApplication.terminate)
            case "w": #selector(NSWindow.performClose)
            default: nil
            }
            return action.map { NSApp.sendAction($0, to: nil, from: self) } ?? false
        }
        override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect {
            Welcome.offScreen ? frame : super.constrainFrameRect(frame, to: screen)
        }
        override func cancelOperation(_ sender: Any?) {}  // Escape skips a step, it does not beep
    }
}
