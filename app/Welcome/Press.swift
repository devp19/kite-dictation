import AppKit

/// Anything here that can be pressed: a block with a side you can see. It goes down at once and springs back up.
@MainActor class Press: NSButton {
    /// Room around the block for its shadow and the sparks.
    private static let air: CGFloat = 20

    var pressed: (() -> Void)?
    /// Held down from elsewhere: by the real key, or because its work is done.
    var stuck = false { didSet { if stuck != oldValue { stuck ? push() : release() } } }
    var silent = false
    private(set) var inside = false
    private var held = false, depth: CGFloat = 0, speed: CGFloat = 0, spark: Double = 1
    private var pushedAt = 0.0, last = 0.0, link: CADisplayLink?

    init(_ title: String) {
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        focusRingType = .exterior
        (target, action) = (self, #selector(tapped))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    /// Where the block is; the view itself is larger.
    var place: CGRect {
        get { frame.insetBy(dx: Self.air, dy: Self.air) }
        set { frame = newValue.insetBy(dx: -Self.air, dy: -Self.air) }
    }
    private var block: CGRect { bounds.insetBy(dx: Self.air, dy: Self.air) }

    /// For subclasses: draw into `r`, `depth` from 0 (up) to 1 (down).
    func paint(_ r: CGRect, _ depth: CGFloat) {}
    var radius: CGFloat { 14 }
    var sparks: Bool { true }
    var sounds: (down: Sound, up: Sound) { (.down, .up) }
    var lag: Double { 0.09 }
    /// What else moves; returns whether it still does.
    func step(_ dt: Double) -> Bool { false }

    override var isFlipped: Bool { true }
    override func draw(_: NSRect) {
        paint(block, depth)
        if spark < 1, sparks { Block.sparks(at: CGPoint(x: block.minX, y: block.minY), spark) }
    }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: block, xRadius: radius, yRadius: radius).fill() }
    override var focusRingMaskBounds: NSRect { block }
    override func hitTest(_ p: NSPoint) -> NSView? { !isHidden && place.contains(p) ? self : nil }

    // MARK: Pressing

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
    override func mouseMoved(with e: NSEvent) { hover(block.contains(convert(e.locationInWindow, from: nil))) }
    override func mouseExited(with _: NSEvent) { hover(false) }
    private func hover(_ on: Bool) { if on != inside { inside = on; needsDisplay = true } }

    override func mouseDown(with _: NSEvent) {
        guard !stuck else { return }
        push()
        var over = true
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let now = block.contains(convert(e.locationInWindow, from: nil))
            if now != over { over = now; now ? push() : release() }
            if e.type == .leftMouseUp { break }
        }
        if over { release(); act() }
    }

    /// Return, Space and VoiceOver.
    @objc private func tapped() {
        guard !stuck else { return }
        push()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [weak self] in self?.release(); self?.act() }
    }

    /// Late enough that the block is seen coming up.
    private func act() { DispatchQueue.main.asyncAfter(deadline: .now() + lag) { [weak self] in self?.pressed?() } }

    private func push() {
        (held, pushedAt, spark) = (true, CACurrentMediaTime(), 0)
        if !silent { sounds.down.play() }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        move()
    }

    private func release() {
        held = false
        if !silent { sounds.up.play() }
        move()
    }

    func move() {
        guard !Motion.reduced, window != nil else { _ = step(1); (depth, spark) = (held ? 1 : 0, 1); needsDisplay = true; return }
        guard link == nil else { return }
        last = CACurrentMediaTime()
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_: CADisplayLink) {
        let now = CACurrentMediaTime(), dt = min(now - last, 0.03)
        last = now
        let down = held || now - pushedAt < 0.06    // the shortest tap still goes all the way in
        let (pull, drag): (CGFloat, CGFloat) = down ? (4200, 120) : (1100, 36)
        for _ in 0..<4 {
            speed += ((down ? 1 : 0) - depth) * pull * dt / 4 - speed * drag * dt / 4
            depth += speed * dt / 4
        }
        spark = min(spark + dt / 0.32, 1)
        let going = step(dt)
        if !going, abs(depth - (down ? 1 : 0)) < 0.004, abs(speed) < 0.05, spark == 1 {
            (depth, speed) = (down ? 1 : 0, 0)
            link?.invalidate()
            link = nil
        }
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { link?.invalidate(); link = nil }
    }
}

/// How a pressable block looks: a face that tapers up from its side, like the cap of a key.
@MainActor enum Block {
    struct Look { let light, face, side, foot, ink: NSColor }
    static let blue = Look(light: Sky.mix(0x6BA2FF, 0x6C9DFF), face: Sky.mix(0x3B78F2, 0x4079F0), side: Sky.mix(0x2456BD, 0x2650AE), foot: Sky.mix(0x173E93, 0x15317A), ink: .white)
    static let plain = Look(light: Sky.mix(0xFFFFFF, 0x4A5E9F), face: Sky.mix(0xEDF4FF, 0x36487F), side: Sky.mix(0xB7CDEE, 0x202D5C), foot: Sky.mix(0x94B0DC, 0x141E45), ink: Sky.ink)

    /// Paints the block and returns the face, where the words go.
    @discardableResult static func paint(_ r: CGRect, _ radius: CGFloat, _ look: Look, _ depth: CGFloat, tall: CGFloat = 9, lift: Bool = false) -> CGRect {
        let sink = tall * 0.78 * depth - (lift ? 1 * max(0, 1 - depth) : 0)
        let face = CGRect(x: r.minX + 2.5, y: r.minY + sink, width: r.width - 5, height: r.height - tall)
        let body = CGRect(x: r.minX, y: face.minY + 3, width: r.width, height: r.maxY - face.minY - 3)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = Sky.mix(0x1B3A78, 0x030716, 0.34, 0.6)
        (shadow.shadowBlurRadius, shadow.shadowOffset) = (11 - 6 * depth, CGSize(width: 0, height: -(5 - 3 * depth)))
        shadow.set()
        look.foot.setFill()
        NSBezierPath(roundedRect: body, xRadius: radius + 1.5, yRadius: radius + 1.5).fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGradient(starting: look.side, ending: look.foot)?.draw(in: NSBezierPath(roundedRect: body, xRadius: radius + 1.5, yRadius: radius + 1.5), angle: 90)
        let top = NSBezierPath(roundedRect: face, xRadius: radius, yRadius: radius)
        NSGradient(starting: look.light, ending: look.face)?.draw(in: top, angle: 90)
        // A shallow dish, and light along the upper edge.
        let dish = NSBezierPath(roundedRect: face.insetBy(dx: 3.5, dy: 3), xRadius: radius - 3, yRadius: radius - 3)
        NSGradient(starting: look.face.withAlphaComponent(0.55), ending: look.light.withAlphaComponent(0.55))?.draw(in: dish, angle: 90)
        NSGraphicsContext.saveGraphicsState()
        top.addClip()
        let rim = NSBezierPath(roundedRect: face.insetBy(dx: 0.5, dy: 0.5).offsetBy(dx: 0, dy: 0.5), xRadius: radius, yRadius: radius)
        NSColor(white: 1, alpha: 0.3).setStroke()
        rim.stroke()
        if depth > 0.01 { NSColor(srgbRed: 0.04, green: 0.12, blue: 0.35, alpha: 0.10 * min(depth, 1)).setFill(); top.fill() }
        NSGraphicsContext.restoreGraphicsState()
        return face
    }

    /// Three short lines that jump off the corner. `t` runs from 0 to 1.
    static func sparks(at corner: CGPoint, _ t: Double) {
        let out = 1 - pow(1 - t, 3)
        for angle in [-165.0, -135, -105] {
            let a = angle * .pi / 180, from = 3 + 7 * out, length = 7 * sin(.pi * min(t * 1.15, 1))
            let line = NSBezierPath()
            line.move(to: CGPoint(x: corner.x + 3 + cos(a) * from, y: corner.y + 3 + sin(a) * from))
            line.line(to: CGPoint(x: corner.x + 3 + cos(a) * (from + length), y: corner.y + 3 + sin(a) * (from + length)))
            (line.lineWidth, line.lineCapStyle) = (2.4, .round)
            Sky.accent.withAlphaComponent(1 - t * t).setStroke()
            line.stroke()
        }
    }
}
