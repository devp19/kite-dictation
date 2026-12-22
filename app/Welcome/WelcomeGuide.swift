import AppKit

/// A small Kite beside System Settings that shows what to switch on. It follows the window, never takes
/// the focus, and leaves with it. Where windows are needs no permission; what is in them is never read.
@MainActor final class Guide {
    enum Side { case left, right }        // the side of the card that points at Settings

    let permission: Permissions
    var onAppear: (() -> Void)?           // Settings is there
    var onLeave: (() -> Void)?            // Settings was closed, or they want to go back
    var onRestart: (() -> Void)?
    /// Screen Recording is on, but macOS shows a running app nothing until it starts again.
    var wantsRestart = false { didSet { if wantsRestart != oldValue { card.state = .restart; resize() } } }

    static var settingsApp: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first }
    /// Settings' window in AppKit's coordinates. Nil when it is closed, hidden or minimised. The demo has its own.
    static var settingsFrame: () -> CGRect? = {
        guard let pid = settingsApp?.processIdentifier, let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in windows where w[kCGWindowOwnerPID as String] as? pid_t == pid && w[kCGWindowLayer as String] as? Int == 0 {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.width > 400, r.height > 300 else { continue }
            return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
        }
        return nil
    }
    /// They went to another app. The password window is not one: it has no icon in the Dock.
    static var elsewhere: () -> Bool = {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else { return false }
        return front.activationPolicy == .regular && front.bundleIdentifier != "com.apple.systempreferences"
    }
    static var room: (CGRect) -> CGRect? = { frame in
        let shared = { (s: NSScreen) in let r = s.frame.intersection(frame); return r.isNull ? 0 : r.width * r.height }
        return NSScreen.screens.max { shared($0) < shared($1) }?.visibleFrame
    }

    let panel: NSPanel
    private let card: GuideCard, cloud: Cloud, party = Party()
    private var place: CGPoint?, seen = false, closing = false, waited = 0.0, missing = 0.0
    private var target: CGRect?, looked: CFTimeInterval = 0, moved: CFTimeInterval = 0

    init(_ permission: Permissions) {
        self.permission = permission
        card = GuideCard(permission)
        cloud = Cloud(frame: .zero)
        panel = Quiet(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating             // above Settings, below the questions macOS asks
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.title = "Kite’s guide"
        let view = Flipped()
        view.wantsLayer = true
        panel.contentView = view
        view.addSubview(card)
        view.addSubview(cloud)
        view.layer?.addSublayer(party.layer)
        party.layer.zPosition = 10
        card.back.pressed = { [weak self] in self?.leave() }
        card.restart.pressed = { [weak self] in self?.onRestart?() }
        resize()
    }

    private func resize() {
        card.arrange()
        let size = card.frame.size
        panel.setContentSize(size)
        cloud.frame = CGRect(origin: .zero, size: size)
        cloud.move(to: CGPoint(x: size.width / 2, y: 50), side: 132, now: true)
        panel.contentView?.needsDisplay = true
    }

    func close() {
        closing = true
        panel.orderOut(nil)
    }

    private func leave() {
        guard !closing else { return }
        close()
        onLeave?()
    }

    /// Returns how long the party lasts.
    func celebrate() -> Double {
        guard panel.isVisible else { return 0 }
        card.state = .done
        cloud.cheer()
        if !Motion.reduced { party.burst(at: CGPoint(x: panel.frame.width / 2, y: 70), big: false) }
        return 1.5
    }

    func step(_ now: CFTimeInterval, _ dt: Double) {
        guard !closing else { return }
        // Every frame while Settings moves, a few times a second while it rests.
        if now - looked > (now - moved < 0.6 ? 0 : 0.12) {
            looked = now
            let found = Self.settingsFrame()
            if found != target { moved = now }
            target = found
        }
        guard let target else {
            // Opening takes a moment, and so does switching panes. Closed for good: back to the welcome window.
            waited += dt
            missing += dt
            if card.state != .done { panel.orderOut(nil) }
            if card.state != .done, seen ? missing > 0.7 : waited > 12 { leave() }
            return
        }
        missing = 0
        if !seen { seen = true; onAppear?() }
        guard !Self.elsewhere(), let room = Self.room(target) else { place = nil; return panel.orderOut(nil) }

        let (spot, side) = Self.spot(beside: target, in: room, size: panel.frame.size)
        card.side = side
        if place == nil || Motion.reduced { place = spot }
        _ = Motion.chase(&place!.x, spot.x, dt, tau: 0.05)
        _ = Motion.chase(&place!.y, spot.y, dt, tau: 0.05)
        panel.setFrameOrigin(place!)
        if !panel.isVisible {
            panel.orderFrontRegardless()
            cloud.arrive()
            NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [.announcement: card.spoken, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        cloud.step(now, dt)
        card.step(dt)
    }

    /// Right of Settings, else left, else over its sidebar: never over the list and its switches.
    static func spot(beside s: CGRect, in room: CGRect, size: CGSize) -> (CGPoint, Side) {
        let edge = GuideCard.margin - 4, y = min(max(s.midY - size.height / 2 + 20, room.minY - edge), room.maxY - size.height + 10)
        if s.maxX + size.width - 2 * edge <= room.maxX { return (CGPoint(x: s.maxX - edge, y: y), .left) }
        if s.minX - size.width + 2 * edge >= room.minX { return (CGPoint(x: s.minX - size.width + edge, y: y), .right) }
        let sidebar: CGFloat = 226
        return (CGPoint(x: max(s.minX + sidebar - size.width + edge, room.minX - edge), y: max(s.minY - edge, room.minY - edge)), .right)
    }

    private final class Quiet: NSPanel {
        override var canBecomeKey: Bool { true }   // for the keyboard and VoiceOver, never by itself
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    }
}

/// What the guide says: Kite's icon to drag, her row with a switch, or the steps of macOS 27.3.
@MainActor final class GuideCard: Flipped {
    enum State { case show, dropped, restart, done }
    static let margin: CGFloat = 26, width: CGFloat = 264
    private static let top: CGFloat = 62

    var state = State.show { didSet { if state != oldValue { refresh() } } }
    var side = Guide.Side.left { didSet { if side != oldValue { needsDisplay = true } } }
    let back = Pill("Go back", .plain, size: 12), restart = Pill("Restart Kite", .primary, size: 13)

    private let permission: Permissions, icon: NSImage
    private let title = Sky.label("", Sky.round(17, .bold), Sky.ink), text = Sky.label("", .systemFont(ofSize: 12.5), Sky.soft)
    private let foot = Sky.label("", .systemFont(ofSize: 11.5), Sky.soft)
    private lazy var tile = Tile(icon)
    private var steps: [NSTextField] = [], row: CGRect?, t = 0.0

    /// Kite as she is in the Applications folder.
    static var app = Bundle.main.bundleURL

    init(_ permission: Permissions) {
        self.permission = permission
        icon = NSWorkspace.shared.icon(forFile: Self.app.path)
        super.init(frame: .zero)
        for view in [title, text, foot, tile, restart, back] { addSubview(view) }
        tile.onDrop = { [weak self] in self?.state = .dropped }
        if permission.isOverride {
            for line in ["Click + under the list and add Kite from Applications.", "Choose Override (or Bypass) System Protections, not Choose Apps.",
                         "Click OK on each point, then Allow.", "Confirm with Touch ID or your password."] {
                let l = Sky.label(line, .systemFont(ofSize: 12.5), Sky.ink, centred: false)
                steps.append(l)
                addSubview(l)
            }
        }
        refresh()
    }
    required init?(coder: NSCoder) { nil }

    var spoken: String { ([title.stringValue, text.stringValue] + steps.filter { !$0.isHidden }.map(\.stringValue) + [foot.stringValue]).joined(separator: " ") }

    private var drops: Bool { permission.takesDrops && (state == .show || state == .dropped) }

    private func refresh() {
        switch state {
        case .show where permission.isOverride:
            title.stringValue = "Add me here"
            text.stringValue = "In \(permission.pane). macOS warns you, because this can do a lot. I use it to notice your key and type for you."
            foot.stringValue = ""
        case .show:
            title.stringValue = drops ? "Drag me into the list" : "Switch me on"
            text.stringValue = drops ? "" : "Find Kite and flip the switch."
            foot.stringValue = drops ? "Already there? Just flip the switch." : ""
        case .dropped:
            title.stringValue = "Got it!"
            text.stringValue = ""
            foot.stringValue = "macOS may ask for Touch ID or your password. Then check the switch is on."
        case .restart:
            title.stringValue = "One quick restart"
            text.stringValue = "It’s switched on. macOS lets me see only after I start again. I’ll come back right here."
            foot.stringValue = ""
        case .done:
            title.stringValue = "Thank you!"
            text.stringValue = "That’s all I needed here."
            foot.stringValue = ""
        }
        arrange()
        needsDisplay = true
    }

    /// Stacks what is there and takes the height it needs. While something is celebrated the card keeps its size.
    func arrange() {
        let x = Self.margin + 18, wide = Self.width - 36
        var y = Self.top + 40
        let put = { (l: NSTextField, inset: CGFloat, gap: CGFloat) in
            l.isHidden = l.stringValue.isEmpty
            guard !l.isHidden else { return }
            let h = ceil(l.sizeThatFits(CGSize(width: wide - inset, height: 400)).height)
            l.frame = CGRect(x: x + inset, y: y, width: wide - inset, height: h)
            y += h + gap
        }
        put(title, 0, 6)
        put(text, 0, 12)
        tile.isHidden = !drops
        if drops { tile.frame = CGRect(x: Self.margin + Self.width / 2 - 44, y: y + 4, width: 88, height: 88); y += 106 }
        for s in steps { if state == .show { put(s, 28, 9) } else { s.isHidden = true } }
        row = nil
        if !permission.isOverride, state == .show || state == .dropped { row = CGRect(x: x, y: y, width: wide, height: 42); y += 54 }
        put(foot, 0, 10)
        restart.isHidden = state != .restart
        if state == .restart { restart.place = CGRect(x: Self.margin + (Self.width - 150) / 2, y: y, width: 150, height: 42); y += 52 }
        back.isHidden = state == .done
        back.place = CGRect(x: Self.margin + (Self.width - back.fitting) / 2, y: y - 2, width: back.fitting, height: 24)
        if state == .done, frame.height > 0 { title.frame.origin.y = frame.height / 2 + 22; text.frame.origin.y = frame.height / 2 + 50; return }
        setFrameSize(CGSize(width: Self.width + 2 * Self.margin, height: y + 32 + Self.margin))
    }

    func step(_ dt: Double) {
        guard !Motion.reduced else { return }
        t += dt
        needsDisplay = true
    }

    override func draw(_: NSRect) {
        let box = CGRect(x: Self.margin, y: Self.top, width: Self.width, height: bounds.height - Self.top - Self.margin)
        let shape = NSBezierPath(roundedRect: box, xRadius: 22, yRadius: 22), beak = NSBezierPath()
        let edge = side == .left ? box.minX : box.maxX, out: CGFloat = side == .left ? -11 : 11, y = box.midY
        beak.move(to: CGPoint(x: edge - out * 0.2, y: y - 13))
        beak.curve(to: CGPoint(x: edge + out, y: y), controlPoint1: CGPoint(x: edge, y: y - 6), controlPoint2: CGPoint(x: edge + out, y: y - 4))
        beak.curve(to: CGPoint(x: edge - out * 0.2, y: y + 13), controlPoint1: CGPoint(x: edge + out, y: y + 4), controlPoint2: CGPoint(x: edge, y: y + 6))
        shape.append(side == .left ? beak.reversed : beak)  // same direction as the card, or it cuts a hole
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        (shadow.shadowColor, shadow.shadowBlurRadius, shadow.shadowOffset) = (NSColor(srgbRed: 0.05, green: 0.12, blue: 0.3, alpha: 0.32), 20, CGSize(width: 0, height: -5))
        shadow.set()
        Sky.low.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: Sky.mix(0xDCEBFF, 0x1A2850), ending: Sky.mix(0xFFFFFF, 0x24386B))?.draw(in: shape, angle: 90)

        for (i, s) in steps.enumerated() where !s.isHidden {
            let dot = CGRect(x: Self.margin + 18, y: s.frame.minY - 1, width: 19, height: 19)
            Sky.box(dot, 9.5, Sky.blue, stroke: nil)
            Sky.write("\(i + 1)", Sky.round(11.5, .bold), .white, at: CGPoint(x: dot.midX, y: dot.minY + 2), centred: true)
        }
        if state == .done {
            let disc = CGRect(x: box.midX - 21, y: bounds.height / 2 - 30, width: 42, height: 42)
            Sky.box(disc, 21, Sky.blue, stroke: nil)
            Page.tick(in: disc.insetBy(dx: 12, dy: 12.5), 4)
        }
        if drops, state == .show { arrows() }
        if let row { drawRow(row) }
    }

    /// Chevrons run from her icon towards the list.
    private func arrows() {
        let way: CGFloat = side == .left ? -1 : 1
        for i in 0..<3 {
            let wave = Motion.reduced ? 0.7 : 0.25 + 0.75 * max(0, sin(t * 4 - Double(i) * 0.9))
            let x = tile.frame.midX + way * (62 + CGFloat(i) * 13), y = tile.frame.midY, p = NSBezierPath()
            p.move(to: CGPoint(x: x - way * 4, y: y - 8))
            p.line(to: CGPoint(x: x + way * 3, y: y))
            p.line(to: CGPoint(x: x - way * 4, y: y + 8))
            (p.lineWidth, p.lineCapStyle, p.lineJoinStyle) = (3.5, .round, .round)
            Sky.accent.withAlphaComponent(wave).setStroke()
            p.stroke()
        }
    }

    /// Her line as Settings shows it. A pointer comes and flips the switch, again and again.
    private func drawRow(_ r: CGRect) {
        let u = Motion.reduced ? 2.5 : t.truncatingRemainder(dividingBy: 3.6), on = Figure.ramp(u, 1.05, 1.25) * (1 - Figure.ramp(u, 3.35, 3.55))
        Sky.box(r, 11, Sky.card)
        icon.draw(in: CGRect(x: r.minX + 10, y: r.midY - 12, width: 24, height: 24), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        Sky.write("Kite", .systemFont(ofSize: 13), Sky.ink, at: CGPoint(x: r.minX + 42, y: r.midY - 8))
        let s = CGRect(x: r.maxX - 48, y: r.midY - 10, width: 36, height: 20)
        Sky.box(s, 10, Sky.mix(0xC9D2E0, 0x4A587F), stroke: nil)
        Sky.box(s, 10, Sky.blue.withAlphaComponent(on), stroke: nil)
        Sky.box(CGRect(x: s.minX + 2 + 13 * on, y: s.minY + 2, width: 19, height: 16), 8, .white, stroke: nil)
        guard !Motion.reduced else { return }
        let come = Figure.ramp(u, 0.2, 0.85), go = Figure.ramp(u, 1.7, 2.1), press = Figure.ramp(u, 0.92, 1.02) * (1 - Figure.ramp(u, 1.1, 1.25))
        let at = CGPoint(x: s.midX + 2 - 46 * (1 - come), y: s.midY + 2 + 16 * (1 - come)), size = 19 * (1 - 0.14 * press)
        NSCursor.arrow.image.draw(in: CGRect(x: at.x - 4, y: at.y - 2, width: size * 0.9, height: size * 1.25), from: .zero, operation: .sourceOver, fraction: come * (1 - go), respectFlipped: true, hints: nil)
    }

    /// Her icon, to be dropped into the list.
    private final class Tile: Flipped, NSDraggingSource {
        var onDrop: (() -> Void)?
        private let icon: NSImage
        private var away = false { didSet { needsDisplay = true } }

        init(_ icon: NSImage) {
            self.icon = icon
            super.init(frame: .zero)
            toolTip = "Drag me into the list"
            setAccessibilityElement(true)
            setAccessibilityRole(.image)
            setAccessibilityLabel("Kite’s icon, to drag into the list. Without a mouse: press the add button under the list and choose Kite in Applications.")
        }
        required init?(coder: NSCoder) { nil }

        override func draw(_: NSRect) {
            let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 20, yRadius: 20)
            Sky.card.withAlphaComponent(0.75).setFill()
            frame.fill()
            (frame.lineWidth) = 1.5
            frame.setLineDash([5, 4], count: 2, phase: 0)
            Sky.accent.withAlphaComponent(0.6).setStroke()
            frame.stroke()
            icon.draw(in: bounds.insetBy(dx: 11, dy: 11), from: .zero, operation: .sourceOver, fraction: away ? 0.25 : 1, respectFlipped: true, hints: nil)
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with _: NSEvent) {}
        override func mouseDragged(with event: NSEvent) {
            guard !away else { return }
            away = true
            let item = NSDraggingItem(pasteboardWriter: GuideCard.app as NSURL)
            item.setDraggingFrame(bounds.insetBy(dx: 11, dy: 11), contents: icon)
            beginDraggingSession(with: [item], event: event, source: self)
        }
        func draggingSession(_: NSDraggingSession, sourceOperationMaskFor _: NSDraggingContext) -> NSDragOperation { [.copy, .link, .generic] }
        func draggingSession(_: NSDraggingSession, endedAt _: NSPoint, operation: NSDragOperation) {
            away = false
            if operation != [] { onDrop?() }
        }
    }
}
