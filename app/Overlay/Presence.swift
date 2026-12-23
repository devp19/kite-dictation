import AppKit

/// Kite on screen: the sprite that drops out of the notch, its status pill, and your words underneath.
@MainActor final class Presence {
    let panel: Panel
    var onStop: (() -> Void)?

    var mode = Stage.Mode.idle { didSet { if mode != .idle { intro = nil }; if mode != oldValue { jelly.speed += 3 }; refreshPill() } }
    var level: CGFloat = 0
    var label: String? { didSet { refreshPill() } }
    var icon: NSImage? { didSet { refreshPill() } }
    var captionOnDark = false { didSet { if captionOnDark != oldValue { tintCaption() } } }

    private static let small: CGFloat = 124, large: CGFloat = 250, pillHeight: CGFloat = 26, margin: CGFloat = 40
    private static let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)

    let sprite = Sprite()
    private let glass: CAMetalLayer?
    private let pill = CALayer(), status = CATextLayer(), stop = CAShapeLayer(), badge = CALayer()
    private let words = Words(.systemFont(ofSize: 17, weight: .medium), CGColor(gray: 1, alpha: 1), leading: 20, width: 560, kern: -0.17, centred: true)
    private let quotes = [CATextLayer(), CATextLayer()]
    private let button = Button()

    private var top: CGFloat = 0, centre = CGPoint.zero       // the notch's height; the panel's origin on screen
    private var look = Sprite.Look()
    private var out = Spring(), jelly = Spring.jelly(), perk = Spring.jelly(), landed = false, pillShown: CGFloat = 0, pillWidth: CGFloat = 0, captioned: CGFloat = 0
    private var loudness: CGFloat = 0, writing: CGFloat = 0, gaze = CGPoint.zero
    private var size: CGFloat = 0, nextBlink = 0.0
    private(set) var wantsCaption = false
    private var intro: Double?                                // seconds since startup began, while it plays

    init() {
        panel = Panel(view: button, clickable: true)
        glass = sprite?.layer(size: Self.small)
        pill.backgroundColor = CGColor(gray: 1, alpha: 0.94)
        pill.cornerRadius = Self.pillHeight / 2
        pill.cornerCurve = .continuous
        pill.shadowOpacity = 0.16
        pill.shadowRadius = 9
        pill.shadowOffset = CGSize(width: 0, height: 3)
        pill.actions = ["bounds": NSNull(), "position": NSNull()]
        status.font = Self.font
        status.fontSize = Self.font.pointSize
        status.foregroundColor = CGColor(srgbRed: 0.09, green: 0.10, blue: 0.14, alpha: 1)
        status.actions = Motion.abrupt
        stop.path = Self.stopSign
        stop.fillColor = CGColor(srgbRed: 0.05, green: 0.06, blue: 0.10, alpha: 1)
        stop.fillRule = .evenOdd
        badge.contentsGravity = .resizeAspect
        badge.bounds.size = CGSize(width: 16, height: 16)
        for layer in [badge, status, stop] { pill.addSublayer(layer) }
        words.maxLines = 3
        words.layer.opacity = 0
        for quote in quotes { quote.actions = Motion.abrupt; quote.bounds.size = CGSize(width: 12, height: 24); words.layer.addSublayer(quote) }
        for layer in [glass, pill, words.layer].compactMap({ $0 }) { panel.content.addSublayer(layer) }
        button.pressed = { [weak self] in self?.onStop?() }
        tintCaption()
    }

    /// A disc with a rounded square cut out of it.
    private static let stopSign: CGPath = {
        let p = CGMutablePath()
        p.addEllipse(in: CGRect(x: 0, y: 0, width: 15, height: 15))
        p.addRoundedRect(in: CGRect(x: 4.6, y: 4.6, width: 5.8, height: 5.8), cornerWidth: 1.4, cornerHeight: 1.4)
        return p
    }()

    func move(to screen: NSScreen) {
        top = screen.safeAreaInsets.top
        let size = CGSize(width: 560 + 2 * Self.margin, height: top + Self.large + 60 + 60)
        panel.place(CGRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.maxY - size.height, width: size.width, height: size.height))
        for layer in [status, stop, badge, pill] + quotes { layer.contentsScale = screen.backingScaleFactor }
        words.scale = screen.backingScaleFactor
        glass?.contentsScale = screen.backingScaleFactor
        self.size = 0
    }

    // MARK: Startup

    /// She drops out of the notch, splats, jiggles, opens her eyes, waves, blinks and settles under it.
    func start() { (intro, landed) = (0, false) }

    private static let introLength = 2.8

    private func introduce(_ t: Double) {
        let ramp = { (from: Double, to: Double) -> Float in
            let u = Float(min(max((t - from) / (to - from), 0), 1))
            return u * u * (3 - 2 * u)
        }
        look.open = ramp(1.0, 1.14) * (1 - ramp(2.12, 2.19) * (1 - ramp(2.21, 2.32)))
        guard !Motion.reduced else { return }
        // Falls, stretched thin, then lands with a splat.
        let fall = min(t / 0.36, 1)
        out.value = fall * fall
        if fall < 1 { jelly.value = -0.30 * fall } else if !landed { landed = true; jelly = .jelly(0.46) }
        look.wave = ramp(1.2, 1.42) * (1 - ramp(1.95, 2.15))
    }

    // MARK: Status pill

    private func refreshPill() {
        guard mode != .idle else { return }
        let text = label ?? (mode == .listening ? "Listening" : "Tidying up")
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: Self.font]).width) + 1
        let lead: CGFloat = icon == nil ? 13 : 31
        if let icon { badge.contents = icon.layerContents(forContentsScale: panel.backingScaleFactor) }
        Motion.still {
            badge.isHidden = icon == nil
            badge.position = CGPoint(x: 16, y: Self.pillHeight / 2)
            status.string = text
            status.frame = CGRect(x: lead, y: 5, width: textWidth, height: 17)
        }
        targetWidth = lead + textWidth + 7 + 15 + 6
        if pillShown < 0.05 { pillWidth = targetWidth }
    }
    private var targetWidth: CGFloat = 100

    // MARK: Caption

    /// What you said goes in quotes; what Kite says does not.
    func caption(_ text: String?, quoted: Bool = true) {
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        wantsCaption = !text.isEmpty
        guard wantsCaption else { return }
        if captioned == 0 { words.clear() }
        words.set(text)
        guard let ends = words.ends else { return }
        Motion.still {
            quotes[0].position = CGPoint(x: ends.start.x - 1.5, y: ends.start.y + 12)
            quotes[1].position = CGPoint(x: ends.end.x + 6, y: ends.end.y + 12)
            for quote in quotes { quote.opacity = quoted ? 0.35 : 0 }
        }
    }

    private func tintCaption() {
        let ink = captionOnDark ? CGColor(gray: 1, alpha: 1) : CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        (words.color, words.halo) = (ink, captionOnDark ? .black : .white)
        Motion.still {
            for (quote, text) in zip(quotes, ["\u{201C}", "\u{201D}"]) {
                quote.string = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .medium), .foregroundColor: ink])
            }
        }
    }

    // MARK: Motion

    /// Alive while visible: breathing, blinking and looking around need every frame.
    func step(_ now: CFTimeInterval, _ dt: Double) -> Bool {
        if let t = intro {
            introduce(t)
            intro = t > Self.introLength ? nil : t + dt
        } else {
            look.wave = 0
            blink(now)
        }
        let present = mode != .idle || intro != nil || wantsCaption
        out.chase(present ? 1 : 0, dt)
        jelly.chase(0, dt)
        perk.chase(mode == .listening ? 1 : 0, dt)
        _ = Motion.chase(&pillShown, mode != .idle ? 1 : 0, dt, tau: 0.06, within: 0.01)
        _ = Motion.chase(&pillWidth, targetWidth, dt, within: 0.2)
        _ = Motion.chase(&captioned, wantsCaption ? 1 : 0, dt, tau: 0.05, within: 0.01)
        _ = Motion.chase(&loudness, mode == .listening ? level : 0, dt, tau: 0.045, within: 0.004)
        _ = Motion.chase(&writing, mode == .writing ? 1 : 0, dt, tau: 0.1, within: 0.01)
        if captioned == 0, !words.isEmpty { words.clear(); for quote in quotes { quote.opacity = 0 } }

        let visible = present || out.value > 0.01 || captioned > 0
        if visible != panel.isVisible { if visible { panel.orderFrontRegardless() } else { panel.orderOut(nil) } }
        guard visible else { return false }
        layout(dt)
        if let sprite, let glass, out.value > 0.01 { sprite.draw(look, on: glass) }
        return true
    }

    private func blink(_ now: CFTimeInterval) {
        if now > nextBlink + 0.16 { nextBlink = now + .random(in: 2.2...5.5) }
        let u = (now - nextBlink) / 0.16
        look.open = u > 0 && u < 1 ? Float(abs(u * 2 - 1)) : 1
    }

    private func layout(_ dt: Double) {
        guard let glass else { return }
        // Big and lower while it introduces itself, then it eases up to its working size.
        let introducing = intro.map { $0 < 2.2 } ?? false
        let want = introducing ? Self.large : Self.small
        if size == 0 { size = want }
        _ = Motion.chase(&size, want, dt, tau: 0.10, within: 0.5)
        let drawn = size > Self.small ? Self.large : Self.small
        if glass.bounds.width != drawn {
            glass.bounds.size = CGSize(width: drawn, height: drawn)
            glass.drawableSize = CGSize(width: drawn * glass.contentsScale, height: drawn * glass.contentsScale)
        }
        let midX = panel.content.bounds.midX, shown = Motion.reduced ? 1 : out.value
        // The sprite fills about 60% of its layer; the rest is glow.
        let y = top + size * 0.36 + 2 - (1 - shown) * (size * 0.7 + top)
        glass.position = CGPoint(x: midX, y: y)
        glass.transform = CATransform3DMakeScale(size / drawn * (0.35 + 0.65 * shown), size / drawn * (0.35 + 0.65 * shown), 1)
        glass.opacity = Float(min(out.value * 2.5, 1))

        let below = top + Self.small * 0.68 + 1 // she sits on it
        pill.bounds.size = CGSize(width: pillWidth, height: Self.pillHeight)
        pill.shadowPath = CGPath(roundedRect: pill.bounds, cornerWidth: Self.pillHeight / 2, cornerHeight: Self.pillHeight / 2, transform: nil)
        pill.position = CGPoint(x: midX, y: below + Self.pillHeight / 2 - 8 * (1 - pillShown))
        pill.opacity = Float(pillShown)
        stop.position = CGPoint(x: pillWidth - 6 - 15, y: (Self.pillHeight - 15) / 2)
        let captionTop = mode == .idle && intro == nil && pillShown < 0.5 ? below + 8 : below + Self.pillHeight + 12
        words.layer.position = CGPoint(x: midX - 280, y: captionTop)
        words.layer.opacity = Float(captioned)

        // Look toward the pointer; take clicks only on the pill.
        let mouse = panel.convertPoint(fromScreen: NSEvent.mouseLocation), h = panel.content.bounds.height
        let to = CGPoint(x: mouse.x - midX, y: mouse.y - (h - y)), far = max(hypot(to.x, to.y), 1), pull = min(far / 260, 1)
        _ = Motion.chase(&gaze.x, to.x / far * pull, dt, tau: 0.07, within: 0.001)
        _ = Motion.chase(&gaze.y, to.y / far * pull, dt, tau: 0.07, within: 0.001)
        let onPill = pillShown > 0.5 && pill.frame.insetBy(dx: -4, dy: -4).contains(CGPoint(x: mouse.x, y: h - mouse.y))
        if panel.ignoresMouseEvents == onPill { panel.ignoresMouseEvents = !onPill }

        look.time += Float(dt)
        look.level = Float(loudness)
        (look.squish, look.perk) = Motion.reduced ? (0, 0) : (Float(jelly.value), Float(perk.value))
        look.thinking = Float(writing)
        look.gaze = SIMD2(Float(gaze.x), Float(gaze.y)) * (1 - look.thinking)
    }

    private final class Button: NSView {
        var pressed: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { pressed?() }
    }
}

/// A damped spring, for things that arrive rather than resize.
struct Spring {
    var value: CGFloat = 0, speed: CGFloat = 0
    private var damping: CGFloat?

    init() {}
    /// Wobbles a few times before it rests.
    static func jelly(_ value: CGFloat = 0) -> Spring {
        var s = Spring()
        (s.value, s.damping) = (value, 7)
        return s
    }

    mutating func chase(_ target: CGFloat, _ dt: Double) {
        // Small steps keep it stable when a frame is late.
        for _ in 0..<4 {
            speed += ((target - value) * 260 - speed * (damping ?? (target > value ? 22 : 32))) * dt / 4
            value += speed * dt / 4
        }
        if abs(target - value) < 0.002, abs(speed) < 0.02 { (value, speed) = (target, 0) }
    }
}
