import AppKit

/// Hold the key, talk, let go, or tap it twice, talk and tap once: what you meant is typed where your cursor is.
@MainActor final class App: NSObject, NSApplicationDelegate {
    let stage = Stage()
    private let keys = Keys(), menu = Menu(), update = Update()
    let ears = Ears(source: App.source)
    private lazy var backend = Backend(models: Self.models)

    private var hold = 0                 // increments on every key press; stale async work checks it
    private var turn: UInt64 = 0         // the text we are waiting for
    private var selection: Task<String?, Never>?
    private var reading = false
    private var terms: [String] = [] { didSet { ears.scribe?.names = terms } }    // the names on their screen
    private var learning: Task<Void, Never>?
    private var spokeAt = ContinuousClock.now
    private var awake: (any NSObjectProtocol)? { didSet { oldValue.map(ProcessInfo.processInfo.endActivity) } }
    private(set) var ready = false
    private var introduced = false
    private var welcome: Welcome?

    static var source = AudioSource.microphone
    static var models = URL.applicationSupportDirectory.appending(path: "Kite/models")

    override init() {
        super.init()
        backend.onEvent = { [weak self] in self?.handle($0, $1) }
        keys.onDown = { [weak self] in self?.began() }
        keys.onUp = { [weak self] in self?.ended() }
        keys.onFree = { [weak self] in self?.listenOn() }
        keys.onCancel = { [weak self] in self?.reset() }
        keys.onEscape = { [weak self] in self?.reset() }
        // Minutes of talking are not thrown away by a click. Escape does that.
        stage.onStop = { [weak self] in
            guard let self else { return }
            if keys.isFree { ended() } else { reset() }
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        menu.onHelp = { [weak self] in self?.help($0) }
        menu.onKeyboard = { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) }
        menu.onUpdate = { [weak self] in self?.renew() }
        update.onFound = { [weak self] in self?.found($0) }
        Task { await update.watch() }
        if Welcome.needed { help() } else {
            stage.start()
            Task {
                try? await Task.sleep(for: .seconds(2.2))
                introduced = true
                if stage.mode == .idle, hold == 0 { tell("Hold \(Keys.key.title) and talk, or tap it twice") }
            }
        }
        Task {
            backend.warm()
            ears.warm()
            // Accessibility is granted in Settings while we run; pick it up without a relaunch.
            var tries = 0
            while !keys.start() {
                tries += Keys.trusted() ? 1 : 0
                if tries == 3 {
                    Keys.refused = true
                    if welcome == nil { help() }    // an open one notices by itself
                }
                try? await Task.sleep(for: .seconds(1))
            }
            Keys.refused = false
            Diary.note("started", Permissions.allCases.map { "\($0.rawValue): \($0.granted ? "yes" : "NO")" }.joined(separator: ", "))
        }
    }

    /// The first run, or the way to one permission that is missing.
    private func help(_ permission: Permissions? = nil) {
        if welcome == nil {
            welcome = Welcome { [weak self] in self?.welcome = nil }
            welcome?.ready = ready
        }
        menu.close()
        welcome?.show(permission)
    }

    /// Said once for each version, after that it waits in the menu.
    private func found(_ version: String) {
        menu.update = version
        guard welcome == nil, stage.mode == .idle, UserDefaults.standard.string(forKey: "toldOf") != version else { return }
        UserDefaults.standard.set(version, forKey: "toldOf")
        tell("There’s a newer me. Click the cloud in the menu bar to update.")
    }

    private func renew() {
        menu.update = nil
        tell("Getting the new me…")
        Task {
            do {
                try await update.install()
                Welcome.relaunch()
            } catch {
                Diary.note("no update", "\(error)")
                menu.update = update.version
                fail("The update didn’t work. Try again, or get me from heykite.vercel.app.")
            }
        }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if welcome != nil || Welcome.needed { help() } else { menu.open() }
        return false
    }

    func applicationWillTerminate(_: Notification) {
        ears.scribe?.close()
        backend.close()
    }

    // MARK: Holding the key

    func began() {
        menu.close()    // what they say goes to the app below
        learning?.cancel()
        clear() // starting the microphone ends any earlier recording by itself
        let mine = hold
        backend.warm()
        guard ready else { return tell(menu.status ?? "") }
        stage.icon = NSWorkspace.shared.frontmostApplication?.icon
        stage.mode = .listening
        Task {
            do {
                try await ears.start(
                    onText: { [weak self] in
                        guard let self, hold == mine else { return }
                        spokeAt = .now
                        if Menu.words { stage.caption($0) }
                    },
                    onHeard: { [weak self] in
                        guard let self, hold == mine else { return }
                        backend.hear($0, terms: terms, unsure: ears.unsure)
                    },
                    onLevel: { [weak self] in if self?.hold == mine { self?.stage.level = $0; self?.welcome?.level = $0 } })
            } catch { if hold == mine { fail("I can’t hear you. Check the microphone in System Settings.") } }
        }
        selection = Task { await Hands.selectedText() }
        reading = true
        Task {
            let found = await Context.terms()
            guard hold == mine else { return }
            (terms, reading) = (found, false)
            let more = await Context.beside(found)
            if hold == mine, stage.mode == .listening, !more.isEmpty { terms += more }
        }
    }

    /// Tapped twice. She listens by herself until they tap once more, or have said nothing for five minutes.
    func listenOn() {
        guard stage.mode == .listening else { return keys.drop() }
        let mine = hold
        stage.label = "Tap \(Keys.key.title) when you’re done"
        spokeAt = .now
        // They walk about and touch nothing: the Mac must not fall asleep over it.
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Dictating")
        Task {
            while hold == mine, stage.mode == .listening {
                if .now - spokeAt > .seconds(300) { return ended() }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func ended() {
        guard stage.mode == .listening else { return }
        let mine = hold
        keys.drop()
        awake = nil
        (stage.label, stage.mode) = (nil, .writing)
        Task {
            let spoken = await ears.stop(), selected = await selection?.value ?? ""
            for _ in 0..<20 where reading { try? await Task.sleep(for: .milliseconds(10)) }    // a slow screen must not hold the text up
            guard hold == mine else { return }
            Diary.note("heard", spoken)
            if spoken.isEmpty { welcome?.heard(""); return reset() }
            if Menu.words { stage.caption(spoken) }
            turn = backend.write(spoken, selected: selected, terms: terms, unsure: ears.unsure)
        }
    }

    private func handle(_ id: UInt64, _ event: Backend.Event) {
        switch event {
        case .progress(let p):
            menu.status = "Getting the model… \(Int(p * 100))%"
            welcome?.progress = p
            welcome?.problem = nil
            if hold == 0, introduced {
                stage.label = menu.status
                stage.mode = .writing
            }
        case .ready:
            ready = true
            if ears.scribe == nil { ears.scribe = Scribe(models: Self.models) }    // its model comes after the first one
            menu.status = nil
            welcome?.ready = true
            stage.label = nil
            if hold == 0 { stage.mode = .idle }
        case .error(let message):
            if !ready {
                menu.status = message
                welcome?.problem = message
                Task { try? await Task.sleep(for: .seconds(welcome == nil ? 60 : 5)); backend.warm() }    // the download goes on where it stopped
            }
            fail(message)
        case .done(let text, let ms) where id == turn && turn != 0:
            let mine = hold
            menu.last = text
            Diary.note("typed", "\(Int(ms)) ms  \(text)")
            Task {
                do {
                    let typed = try await Hands.insert(text)
                    welcome?.heard(text)
                    if hold == mine { reset() }
                    learning?.cancel()
                    if Names.learning { learning = Task { await Hands.corrections(of: typed) { [weak self] in self?.learn($0) } } }
                } catch { if hold == mine { fail("I can’t type here. Click the cloud in the menu bar to copy it.") } }
            }
        case .done: break
        }
    }

    // MARK: Saying something back

    /// A line under her that goes away by itself.
    private func tell(_ sentence: String) {
        let mine = hold
        stage.caption(sentence, quoted: false)
        Task {
            try? await Task.sleep(for: .seconds(2 + Double(sentence.count) / 25))
            if hold == mine { stage.caption(nil) }
        }
    }

    /// They put a name right by hand.
    private func learn(_ names: [String]) {
        let new = names.filter { Names.add($0) }
        guard !new.isEmpty else { return }
        Diary.note("learned", new.joined(separator: ", "))
        if stage.mode == .idle { tell("I’ll remember \(new.formatted(.list(type: .and))).") }
    }

    private func fail(_ message: String) {
        Diary.note("failed", message)
        reset()
        tell(message)
    }

    private func reset() {
        keys.drop()
        clear()
        Task { [ears] in _ = await ears.stop() }
    }

    private func clear() {
        hold += 1
        turn = 0
        backend.cancel()
        (selection, reading, terms, awake) = (nil, false, [], nil)
        (stage.label, stage.mode) = (nil, .idle)
        stage.caption(nil)
    }
}
