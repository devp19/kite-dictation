import AppKit
import ServiceManagement

/// What the panel under the menu bar shows: Kite in her sky, and below her everything there is to set.
@MainActor final class MenuCard: Flipped {
    /// Room around the card for its shadow.
    static let margin: CGFloat = 30
    private static let width: CGFloat = 340, side: CGFloat = 20, radius: CGFloat = 26
    private static var wide: CGFloat { width - 2 * side }

    private unowned let owner: Menu
    private let shade = CALayer(), card = Flipped(), body = Flipped()
    private let back = Backdrop(frame: CGRect(x: 0, y: 0, width: width, height: 900)), cloud = Cloud(frame: CGRect(x: 0, y: 0, width: width, height: 170))
    private let title = Sky.label("", Sky.round(22, .bold), Sky.ink), text = Sky.label("", .systemFont(ofSize: 13.5), Sky.soft)
    private var missing: [Permissions] = [], naming = false, emoji = false
    private var link: CADisplayLink?, last = 0.0, checked = 0.0

    init(_ menu: Menu) {
        owner = menu
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(shade)
        (shade.shadowColor, shade.shadowOpacity, shade.shadowRadius, shade.shadowOffset) = (CGColor(srgbRed: 0.05, green: 0.12, blue: 0.3, alpha: 1), 0.32, 14, CGSize(width: 0, height: 6))
        card.wantsLayer = true
        card.layer?.cornerRadius = Self.radius
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        addSubview(card)
        back.light = CGPoint(x: Self.width / 2, y: 76)
        cloud.move(to: CGPoint(x: Self.width / 2, y: 74), side: 168, now: true)
        for view in [back, cloud, title, text, body] { card.addSubview(view) }
    }
    required init?(coder: NSCoder) { nil }

    // MARK: What is on it

    /// Lays everything out anew, for what is true now.
    func build() {
        body.subviews.forEach { $0.removeFromSuperview() }
        missing = Permissions.allCases.filter { !Welcome.has($0) }
        emoji = Self.opensEmoji
        greet()
        if naming { return names() }
        var y: CGFloat = 198
        func add(_ view: NSView, _ height: CGFloat, gap: CGFloat = 14) {
            view.frame = CGRect(x: Self.side, y: y, width: Self.wide, height: height)
            body.addSubview(view)
            y += height + gap
        }

        if let update = owner.update {
            let get = Pill("Update Kite to \(update)", .primary, size: 14)
            get.pressed = { [owner] in owner.close(); owner.onUpdate?() }
            get.place = CGRect(x: Self.side, y: y, width: Self.wide, height: 46)
            body.addSubview(get)
            y += 46 + 16
        }
        if !missing.isEmpty || emoji {
            var rows = missing.map { p in
                let allow = Pill("Allow", p == .screen ? .block : .primary, size: 12.5)
                allow.setAccessibilityLabel("Allow \(p.title)")
                allow.pressed = { [owner] in owner.onHelp?(p) }
                return Plate.Row(p.title, note: p == .screen ? "Optional, for names" : nil, allow)
            }
            if emoji {
                let fix = Pill("Fix", .primary, size: 12.5)
                fix.setAccessibilityLabel("Open Keyboard settings")
                fix.pressed = { [owner] in owner.close(); owner.onKeyboard?() }
                rows.append(Plate.Row("fn may open emoji", note: "Set “Press 🌐 key” to Do Nothing", fix))
            }
            add(Plate(rows), Plate.height(rows.count))
        }

        let heading = Sky.label("Your key", Sky.round(13, .semibold), Sky.soft, centred: false)
        add(heading, 17, gap: 7)
        let keys = KeyRow(small: true) { _ in }
        keys.chosen = Keys.key
        for case let cap as KeyCap in keys.subviews {
            cap.pressed = { [weak self, weak keys] in
                UserDefaults.standard.set(cap.key.rawValue, forKey: "dictateKey")
                keys?.chosen = cap.key
                if self?.emoji == Self.opensEmoji { self?.greet() } else { self?.build() }
                self?.cloud.nudge()
            }
        }
        add(keys, 56, gap: 18)

        let login = SMAppService.mainApp
        let switches = [
            Switch("Show words while I talk", { Menu.words }) { Menu.words = $0 },
            Switch("Open at login", { login.status == .enabled }) { try? $0 ? login.register() : login.unregister() },
            Switch("Look for updates", { Update.wanted }) { Update.wanted = $0 },
        ]
        add(Plate(switches.map { Plate.Row(whole: $0) }), Plate.height(switches.count))

        let known = Names.own, edit = Pill("Edit", .block, size: 12.5)
        edit.setAccessibilityLabel("Edit the names I know")
        edit.pressed = { [weak self] in self?.turn(true) }
        var rows = [Plate.Row("Names I know", note: known.isEmpty ? "Teach me the hard ones" : known.prefix(8).joined(separator: ", "), edit)]
        if !owner.last.isEmpty {
            let copy = Pill("Copy", .block, size: 12.5), words = owner.last
            copy.setAccessibilityLabel("Copy last dictation")
            copy.pressed = { [weak copy] in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(words, forType: .string)
                copy?.title = "Copied"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copy?.title = "Copy" }
            }
            rows.append(Plate.Row(words.replacing("\n", with: " "), note: "Last dictation", copy))
        }
        add(Plate(rows), CGFloat(rows.count) * 47 + 6)

        let quit = Pill("Quit", .block, size: 12.5)
        quit.pressed = { NSApp.terminate(nil) }
        quit.setAccessibilityLabel("Quit Kite")
        quit.place = CGRect(x: Self.width - Self.side - 58, y: y + 2, width: 58, height: 32)
        body.addSubview(quit)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let foot = Sky.label("Kite \(version)\nEverything stays on this Mac", .systemFont(ofSize: 11), Sky.soft, centred: false)
        foot.frame = CGRect(x: Self.side, y: y + 2, width: 200, height: 30)
        body.addSubview(foot)
        size(y + 32 + 20)
    }

    /// The page with the names, in place of everything else.
    private func names() {
        let page = NamesPage(width: Self.width, side: Self.side)
        page.setFrameOrigin(CGPoint(x: 0, y: 194))
        page.onChange = { [weak self] in self?.build(); self?.cloud.cheer() }
        page.onDone = { [weak self] in self?.turn(false) }
        body.addSubview(page)
        size(page.frame.maxY + 20)
        page.focus()
    }

    private func turn(_ naming: Bool) {
        self.naming = naming
        build()
        cloud.nudge()
    }

    private func size(_ y: CGFloat) {
        let size = CGSize(width: Self.width, height: y), box = CGRect(origin: CGPoint(x: Self.margin, y: Self.margin), size: size)
        card.frame = box
        body.frame = CGRect(origin: .zero, size: size)
        back.frame = body.frame
        back.needsDisplay = true
        Motion.still {
            shade.frame = box
            shade.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: Self.radius, cornerHeight: Self.radius, transform: nil)
        }
        owner.place(CGSize(width: size.width + 2 * Self.margin, height: size.height + 2 * Self.margin))
        window?.recalculateKeyViewLoop()
    }

    private static var opensEmoji: Bool { Keys.key == .fn && Keys.fnDoesMore() }

    /// Only the words under her, which change while the model is on its way.
    func greet() {
        let needed = missing.contains { $0 != .screen }
        if naming {
            title.stringValue = "Names I know"
            text.stringValue = "I listen for these, and spell them like this."
        } else {
            title.stringValue = needed ? "I need a hand" : owner.status == nil ? "Ready when you are" : "Almost there"
            text.stringValue = needed ? "Allow this, and I’m all yours." : owner.status ?? "Hold \(Keys.key.title), talk, let go. Or tap it twice,\ntalk, and tap it once when you’re done."
        }
        title.frame = CGRect(x: 12, y: 126, width: Self.width - 24, height: 28)
        text.frame = CGRect(x: Self.side, y: 154, width: Self.wide, height: 34)
    }

    // MARK: Moving

    /// Springs out of the icon, which is `x` from the window's left edge.
    func unfold(from x: CGFloat) {
        last = CACurrentMediaTime()
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
        cloud.nudge()
        guard let layer else { return }
        layer.animate("opacity", from: 0, to: 1, 0.1)
        guard !Motion.reduced else { return }
        let pop = CASpringAnimation(keyPath: "sublayerTransform")
        var small = CATransform3DMakeTranslation(x, Self.margin, 0)
        small = CATransform3DScale(small, 0.86, 0.86, 1)
        small = CATransform3DTranslate(small, -x, -Self.margin, 0)
        (pop.fromValue, pop.toValue) = (small, CATransform3DIdentity)
        (pop.mass, pop.stiffness, pop.damping) = (1, 520, 30)
        pop.duration = pop.settlingDuration
        layer.add(pop, forKey: "pop")
    }

    override func viewDidMoveToWindow() { if window == nil { link?.invalidate(); link = nil } }

    @objc private func tick(_: CADisplayLink) {
        let now = CACurrentMediaTime(), dt = min(now - last, 0.05)
        last = now
        guard window?.isVisible == true else { link?.invalidate(); link = nil; return }
        cloud.step(now, dt)
        guard now - checked > 0.5 else { return }
        checked = now
        if missing != Permissions.allCases.filter({ !Welcome.has($0) }) || emoji != Self.opensEmoji { build(); cloud.cheer() }
    }

    /// She likes to be poked.
    override func mouseDown(with event: NSEvent) {
        let p = card.convert(event.locationInWindow, from: nil)
        guard hypot(p.x - Self.width / 2, p.y - 74) < 52 else { return }
        Sound.poke.play()
        cloud.cheer()
    }
}

/// A light sheet with rows on it.
@MainActor final class Plate: Flipped {
    @MainActor struct Row {
        var name = "", note: String?, control: Press
        init(_ name: String, note: String?, _ control: Pill) { (self.name, self.note, self.control) = (name, note, control) }
        init(whole control: Press) { self.control = control }
    }
    private static let row: CGFloat = 42
    static func height(_ rows: Int) -> CGFloat { CGFloat(rows) * row + 6 }
    private let rows: [Row]

    init(_ rows: [Row]) {
        self.rows = rows
        super.init(frame: .zero)
        for row in rows {
            if !row.name.isEmpty {
                let name = Sky.label(row.name, Sky.round(13.5, .medium), Sky.ink, centred: false)
                (name.maximumNumberOfLines, name.lineBreakMode) = (1, .byTruncatingTail)
                addSubview(name)
                if let note = row.note { addSubview(Sky.label(note, .systemFont(ofSize: 11), Sky.soft, centred: false)) }
            }
            addSubview(row.control)
        }
    }
    required init?(coder: NSCoder) { nil }

    private var each: CGFloat { (bounds.height - 6) / CGFloat(max(rows.count, 1)) }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        var labels = subviews.compactMap { $0 as? NSTextField }.makeIterator()
        for (i, row) in rows.enumerated() {
            let y = 3 + CGFloat(i) * each, mid = y + each / 2
            guard let pill = row.control as? Pill else { row.control.place = CGRect(x: 0, y: y, width: size.width, height: each); continue }
            let width = max(pill.fitting, 78)
            pill.place = CGRect(x: size.width - 12 - width, y: mid - 15, width: width, height: 32)
            let room = size.width - width - 38, two = row.note != nil
            labels.next()?.frame = CGRect(x: 12, y: mid - (two ? 17 : 9), width: room, height: 18)
            if two { labels.next()?.frame = CGRect(x: 12, y: mid + 1, width: room, height: 15) }
        }
    }

    override func draw(_: NSRect) { Sky.box(bounds, 16, Sky.card.withAlphaComponent(0.62)) }
}

/// A name and a sunken track with a block to push across. The whole row can be pressed.
@MainActor final class Switch: Press {
    private let read: () -> Bool
    private var on: Bool { didSet { setAccessibilityValue(on ? 1 : 0) } }
    private var slide = Spring()

    init(_ title: String, _ read: @escaping () -> Bool, _ write: @escaping (Bool) -> Void) {
        (self.read, on) = (read, read())
        super.init(title)
        slide.value = on ? 1 : 0
        setAccessibilityRole(.checkBox)
        setAccessibilitySubrole(.switch)
        setAccessibilityLabel(title)
        setAccessibilityValue(on ? 1 : 0)
        pressed = { [weak self] in
            guard let self else { return }
            write(!on)
            on = read()    // macOS may say no
            move()
        }
    }
    required init?(coder: NSCoder) { nil }

    override var radius: CGFloat { 13 }
    override var sparks: Bool { false }
    override var lag: Double { 0 }
    override var sounds: (down: Sound, up: Sound) { (.shut, on ? .off : .on) }
    override func step(_ dt: Double) -> Bool {
        if Motion.reduced { slide.value = on ? 1 : 0 } else { slide.chase(on ? 1 : 0, dt) }
        return slide.value != (on ? 1 : 0)
    }

    override func paint(_ r: CGRect, _ depth: CGFloat) {
        if inside { Sky.box(r.insetBy(dx: 4, dy: 2), radius, Sky.line.withAlphaComponent(0.22), stroke: nil) }
        Sky.write(title, Sky.round(13.5, .medium), Sky.ink, at: CGPoint(x: r.minX + 14, y: r.midY - 9))

        let track = CGRect(x: r.maxX - 14 - 48, y: r.midY - 13, width: 48, height: 26), shape = NSBezierPath(roundedRect: track, xRadius: 13, yRadius: 13)
        let far = min(max(slide.value, 0), 1)
        Self.empty.setFill()
        shape.fill()
        Sky.blue.withAlphaComponent(far).setFill()
        shape.fill()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        NSGradient(starting: NSColor(srgbRed: 0.04, green: 0.11, blue: 0.29, alpha: 0.28), ending: .clear)?.draw(in: CGRect(x: track.minX, y: track.minY, width: 48, height: 7), angle: 90)
        NSGraphicsContext.restoreGraphicsState()

        // The block: a face, and a side that goes away when it is pushed in.
        let tall = 3 * (1 - depth), face = CGRect(x: track.minX + 3 + 21 * slide.value, y: track.minY + 1.5 + 2.5 * depth, width: 21, height: 21)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        (shadow.shadowColor, shadow.shadowBlurRadius, shadow.shadowOffset) = (NSColor(srgbRed: 0.04, green: 0.11, blue: 0.29, alpha: 0.35), 4, CGSize(width: 0, height: -2))
        shadow.set()
        Self.wall.setFill()
        NSBezierPath(roundedRect: CGRect(x: face.minX, y: face.minY, width: 21, height: 21 + tall), xRadius: 10.5, yRadius: 10.5).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: Self.light, ending: Self.pale)?.draw(in: NSBezierPath(ovalIn: face), angle: 90)
    }
    private static let empty = Sky.mix(0xA9BCDC, 0x46558F), wall = Sky.mix(0xB7CDEE, 0x9DB4DE), light = Sky.mix(0xFFFFFF, 0xFFFFFF), pale = Sky.mix(0xEDF4FF, 0xDDE8FF)
}
