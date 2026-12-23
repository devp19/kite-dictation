import AppKit

/// Colours of the sky by day and by night.
@MainActor enum Sky {
    static func mix(_ day: UInt32, _ night: UInt32, _ dayAlpha: CGFloat = 1, _ nightAlpha: CGFloat = 1) -> NSColor {
        let hex = { (v: UInt32, a: CGFloat) in
            NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
        }
        let (light, dark) = (hex(day, dayAlpha), hex(night, nightAlpha))
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
    static let top = mix(0xBBDAFF, 0x0C1430), low = mix(0xF6FAFF, 0x24386B)
    static let ink = mix(0x14213D, 0xF2F6FF), soft = mix(0x465777, 0xB4C2E2)
    static let card = mix(0xFFFFFF, 0x2D3E72), line = mix(0x9DB9E3, 0x6F86C4, 0.55, 0.7)
    /// Blue for words and thin lines, which need more light at night.
    static let accent = mix(0x2B68E8, 0x9CC0FF)
    static let blue = mix(0x2B68E8, 0x3D7BF7), deep = mix(0x1F56CC, 0x2C64DB)

    static func round(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        return font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
    }

    static func label(_ text: String, _ font: NSFont, _ color: NSColor, centred: Bool = true) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        (l.font, l.textColor, l.isSelectable) = (font, color, false)
        l.alignment = centred ? .center : .left
        return l
    }

    static func write(_ text: String, _ font: NSFont, _ color: NSColor, at p: CGPoint, centred: Bool = false, alpha: CGFloat = 1) {
        let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color.withAlphaComponent(color.alphaComponent * alpha)])
        s.draw(at: CGPoint(x: centred ? p.x - s.size().width / 2 : p.x, y: p.y))
    }

    static func box(_ r: CGRect, _ radius: CGFloat, _ fill: NSColor, stroke: NSColor? = line, width: CGFloat = 1) {
        let path = NSBezierPath(roundedRect: r.insetBy(dx: width / 2, dy: width / 2), xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()
        guard let stroke else { return }
        stroke.setStroke()
        path.lineWidth = width
        path.stroke()
    }
}

class Flipped: NSView { override var isFlipped: Bool { true } }

// MARK: Kite

/// Kite in a window: the same sprite as under the notch.
@MainActor final class Cloud: NSView {
    private static let sprite = Sprite()  // shared: the window and the guide are never up together
    private static let drawn: CGFloat = 260

    var listening = false, level: CGFloat = 0
    private let glass = Cloud.sprite?.layer(size: Cloud.drawn)
    private var look = Sprite.Look(), jelly = Spring.jelly(), hop = Spring.jelly(), perk = Spring.jelly()
    private var place = CGPoint.zero, side: CGFloat = 0, toPlace = CGPoint.zero, toSide: CGFloat = 0
    private var nextBlink = 0.0, wave = 0.0, happy = 0.0, gaze = CGPoint.zero, fall: Double?, loud: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let glass else { return }
        layer?.addSublayer(glass)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Kite, a small cloud with a face")
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        let scale = window?.backingScaleFactor ?? 2
        glass?.contentsScale = scale
        glass?.drawableSize = CGSize(width: Self.drawn * scale, height: Self.drawn * scale)
    }

    func move(to point: CGPoint, side: CGFloat, now: Bool = false) {
        (toPlace, toSide) = (point, side)
        if now || self.side == 0 || Motion.reduced { (place, self.side) = (point, side) }
    }
    /// Drops in from above, splats, and says hello.
    func arrive() { if !Motion.reduced { fall = 0 } }
    func nudge() { jelly.speed += 3 }
    func cheer() {
        happy = 1.5
        guard !Motion.reduced else { return }
        hop.speed += 9
        jelly.speed -= 5
        wave = 1.5
    }

    func step(_ now: CFTimeInterval, _ dt: Double) {
        guard let glass, let sprite = Self.sprite else { return }
        _ = Motion.chase(&place.x, toPlace.x, dt, tau: 0.14)
        _ = Motion.chase(&place.y, toPlace.y, dt, tau: 0.14)
        _ = Motion.chase(&side, toSide, dt, tau: 0.14)
        jelly.chase(0, dt)
        hop.chase(0, dt)
        perk.chase(listening ? 1 : 0, dt)
        _ = Motion.chase(&loud, listening ? level : 0, dt, tau: 0.045, within: 0.004)
        var drop: CGFloat = 0
        if let t = fall {
            let u = min(t / 0.42, 1)
            drop = (1 - u * u) * -(place.y + side)
            if u < 1 { jelly.value = -0.3 * u; fall = t + dt } else { fall = nil; jelly = .jelly(0.46); wave = 2.2 }
        }
        wave = max(wave - dt, 0)
        happy = max(happy - dt, 0)
        look.wave = Float(min(wave * 4, 1))
        if now > nextBlink + 0.16 { nextBlink = now + .random(in: 2.2...5.5) }
        let u = (now - nextBlink) / 0.16
        look.open = happy > 0 ? 0 : u > 0 && u < 1 ? Float(abs(u * 2 - 1)) : 1  // shut eyes are smiling eyes

        if let window {
            let mouse = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            let to = CGPoint(x: mouse.x - place.x, y: place.y - mouse.y), far = max(hypot(to.x, to.y), 1), pull = min(far / 300, 1) * 0.8
            _ = Motion.chase(&gaze.x, to.x / far * pull, dt, tau: 0.09, within: 0.001)
            _ = Motion.chase(&gaze.y, to.y / far * pull, dt, tau: 0.09, within: 0.001)
        }
        look.gaze = SIMD2(Float(gaze.x), Float(gaze.y))
        look.time += Float(dt)
        look.level = Float(loud)
        (look.squish, look.perk) = Motion.reduced ? (0, 0) : (Float(jelly.value), Float(perk.value))
        Motion.still {
            glass.position = CGPoint(x: place.x, y: place.y + drop - max(hop.value, -0.2) * side * 0.35)
            glass.transform = CATransform3DMakeScale(side / Self.drawn, side / Self.drawn, 1)
        }
        sprite.draw(look, on: glass)
    }
}

// MARK: The window's picture

/// Sky, Kite, one page of words, and a quiet line at the bottom.
@MainActor final class Scene: Flipped {
    static let size = CGSize(width: 720, height: 500)
    let cloud = Cloud(frame: CGRect(origin: .zero, size: size))
    private let back = Backdrop(frame: CGRect(origin: .zero, size: size))
    private let dots = Dots(frame: CGRect(x: 280, y: 460, width: 160, height: 20))
    private let status = Sky.label("", .systemFont(ofSize: 11.5), Sky.soft, centred: false)
    private let ring = Ring(frame: CGRect(x: 24, y: 463, width: 14, height: 14))
    private let party = Party()
    private var page: Page?

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        let lock = NSImageView(image: NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)!)
        lock.symbolConfiguration = .init(pointSize: 10, weight: .medium)
        lock.contentTintColor = Sky.soft
        let promise = Sky.label("Everything stays on this Mac", .systemFont(ofSize: 11.5), Sky.soft, centred: false)
        promise.maximumNumberOfLines = 1
        let width = ceil((promise.stringValue as NSString).size(withAttributes: [.font: promise.font!]).width) + 6
        promise.frame = CGRect(x: Self.size.width - 24 - width, y: 462, width: width, height: 16)
        lock.frame = CGRect(x: promise.frame.minX - 17, y: 463, width: 13, height: 13)
        status.frame = CGRect(x: 44, y: 462, width: 230, height: 16)
        for view in [back, cloud, status, ring, dots, lock, promise] { addSubview(view) }
        // Around her, behind the words.
        let floor = Flipped(frame: bounds)
        floor.wantsLayer = true
        floor.layer?.addSublayer(party.layer)
        addSubview(floor)
    }
    required init?(coder: NSCoder) { nil }

    func show(_ page: Page, at index: Int, of count: Int, big: Bool, small: Bool, sliding: Bool) {
        let old = self.page
        self.page = page
        page.arrange(top: big ? 262 : small ? 148 : 206)
        cloud.move(to: CGPoint(x: Self.size.width / 2, y: big ? 146 : small ? 88 : 118), side: big ? 300 : small ? 168 : 216, now: !sliding)
        addSubview(page)
        (dots.count, dots.index) = (count, index)
        back.drift(to: index, sliding: sliding)
        window?.makeFirstResponder(nil)
        window?.defaultButtonCell = page.primary.cell as? NSButtonCell
        guard sliding, let old else { old?.removeFromSuperview(); return }
        let shift: CGFloat = Motion.reduced ? 0 : 46
        page.slide(from: shift, to: 0, opacity: (0, 1), 0.42, delay: 0.08)
        old.slide(from: 0, to: -shift, opacity: (1, 0), 0.22, delay: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { old.removeFromSuperview() }
    }

    func cheer(big: Bool = false) {
        cloud.cheer()
        Sound.done.play()
        if !Motion.reduced { party.burst(at: CGPoint(x: Self.size.width / 2, y: big ? 90 : 120), big: big) }
    }

    func download(_ progress: Double?, ready: Bool, problem: String?) {
        ring.isHidden = progress == nil || ready || problem != nil
        ring.progress = progress ?? 0
        status.stringValue = problem ?? (ready ? "" : progress.map { "Fetching my language model, \(Int($0 * 100))%" } ?? "")
        status.frame.origin.x = ring.isHidden ? 24 : 44
    }

    func step(_ now: CFTimeInterval, _ dt: Double) {
        cloud.step(now, dt)
        page?.step(dt)
    }
}

/// The sky behind her: day or night after the Mac's appearance, with a few far clouds that pass as you go on.
@MainActor final class Backdrop: Flipped {
    /// Where Kite is.
    var light = CGPoint(x: 360, y: 130)
    private let puffs: [(layer: CALayer, home: CGPoint, depth: CGFloat)]

    override init(frame: CGRect) {
        let places: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(70, 120, 230, 0.5), (640, 84, 260, 0.8), (190, 330, 300, 1.0), (700, 350, 340, 1.3), (960, 190, 260, 0.7), (1130, 330, 300, 1.1)]
        puffs = places.map { x, y, width, depth in
            let l = CALayer()
            l.contents = Self.puff
            l.bounds.size = CGSize(width: width, height: width * 0.5)
            l.position = CGPoint(x: x, y: y)
            return (l, l.position, depth)
        }
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        for (i, puff) in puffs.enumerated() {
            layer?.addSublayer(puff.layer)
            guard !Motion.reduced else { continue }
            let a = CABasicAnimation(keyPath: "transform.translation.x")
            (a.fromValue, a.toValue, a.duration, a.autoreverses, a.repeatCount) = (-14, 14, 11 + Double(i) * 2.3, true, .infinity)
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            puff.layer.add(a, forKey: "float")
        }
    }
    required init?(coder: NSCoder) { nil }

    func drift(to index: Int, sliding: Bool) {
        for puff in puffs {
            let x = puff.home.x - CGFloat(index) * 80 * puff.depth
            if sliding, !Motion.reduced { puff.layer.animate("position.x", to: x, 0.9) } else { Motion.still { puff.layer.position.x = x } }
        }
    }

    override func draw(_: NSRect) {
        NSGradient(starting: Sky.top, ending: Sky.low)?.draw(in: bounds, angle: 90)
        let night = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for puff in puffs { puff.layer.opacity = night ? 0.10 : 0.85 }
        // A little light around her.
        NSGradient(starting: Sky.mix(0xFFFFFF, 0x6E97FF, 0.85, 0.28), ending: Sky.mix(0xFFFFFF, 0x6E97FF, 0, 0))?
            .draw(fromCenter: light, radius: 0, toCenter: light, radius: 250, options: [])
        guard night else { return }
        var seed: UInt32 = 7
        let random = { () -> CGFloat in seed = seed &* 1_664_525 &+ 1_013_904_223; return CGFloat(seed >> 8) / CGFloat(1 << 24) }
        for _ in 0..<64 {
            let r = 0.5 + random() * 0.9, light = 0.15 + random() * 0.5, x = random() * bounds.width, y = random() * 300
            if y > 130, abs(x - bounds.midX) < 250 { continue }  // no specks between the words
            NSColor(white: 1, alpha: light).setFill()
            NSBezierPath(ovalIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)).fill()
        }
    }

    /// Soft circles that melt into a cloud.
    private static let puff: CGImage? = {
        let c = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let g = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 1, alpha: 0.75), CGColor(gray: 1, alpha: 0.4), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0, 0.5, 1])!
        for (x, y, r) in [(90, 70, 70), (150, 105, 85), (225, 95, 90), (300, 72, 72), (200, 62, 62), (260, 60, 60)] as [(CGFloat, CGFloat, CGFloat)] {
            c.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
        }
        return c.makeImage()
    }()
}

/// How many steps there are and where we are.
@MainActor private final class Dots: Flipped {
    var count = 0 { didSet { needsDisplay = true } }
    var index = 0 { didSet { needsDisplay = true; setAccessibilityLabel(count > 0 ? "Step \(index + 1) of \(count)" : nil); setAccessibilityElement(count > 0); setAccessibilityRole(.staticText) } }
    override func draw(_: NSRect) {
        guard count > 0 else { return }
        var x = (bounds.width - CGFloat(count - 1) * 14 - 20) / 2
        for i in 0..<count {
            let width: CGFloat = i == index ? 20 : 6
            Sky.box(CGRect(x: x, y: 7, width: width, height: 6), 3, i == index ? Sky.blue : i < index ? Sky.blue.withAlphaComponent(0.45) : Sky.line, stroke: nil)
            x += width + 8
        }
    }
}

@MainActor private final class Ring: Flipped {
    var progress = 0.0 { didSet { needsDisplay = true } }
    override func draw(_: NSRect) {
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        for (color, to) in [(Sky.line, 1.0), (Sky.blue, progress)] {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: centre, radius: 5.5, startAngle: -90, endAngle: -90 + 360 * to)
            arc.lineWidth = 2
            arc.lineCapStyle = .round
            color.setStroke()
            arc.stroke()
        }
    }
}

/// Droplets, crumbs of cloud and a few sparks.
@MainActor final class Party {
    let layer = CAEmitterLayer()

    init() {
        layer.emitterShape = .circle
        layer.birthRate = 0
        let colors: [UInt32] = [0x4E8CFF, 0x9CC4FF, 0xFFFFFF, 0xFFCF5C, 0xFF9DB4]
        layer.emitterCells = colors.enumerated().map { i, hex in
            let c = CAEmitterCell()
            c.contents = Self.drop
            c.color = Sky.mix(hex, hex).cgColor
            (c.birthRate, c.lifetime, c.lifetimeRange) = (70, 1.5, 0.5)
            (c.velocity, c.velocityRange, c.emissionRange) = (250, 130, .pi * 2)
            (c.yAcceleration, c.alphaSpeed) = (260, -0.7)
            (c.scale, c.scaleRange, c.scaleSpeed) = (i == 2 ? 0.26 : 0.2, 0.12, -0.06)
            return c
        }
    }

    func burst(at point: CGPoint, big: Bool) {
        Motion.still {
            layer.emitterPosition = point
            layer.emitterSize = CGSize(width: 60, height: 60)
            layer.beginTime = CACurrentMediaTime()
            layer.birthRate = big ? 4 : 1.6
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [layer] in Motion.still { layer.birthRate = 0 } }
    }

    private static let drop: CGImage? = {
        let c = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fillEllipse(in: CGRect(x: 2, y: 2, width: 36, height: 36))
        return c.makeImage()
    }()
}

// MARK: A page

@MainActor final class Page: Flipped {
    let title: NSTextField, text: NSTextField, middle: NSView?
    let primary: Pill, secondary: Pill

    init(_ title: String, _ text: String, _ middle: NSView? = nil, action: String, other: String? = nil) {
        self.title = Sky.label(title, Sky.round(30, .bold), Sky.ink)
        self.text = Sky.label(text, .systemFont(ofSize: 15), Sky.soft)
        self.middle = middle
        primary = Pill(action, .primary)
        secondary = Pill(other ?? "", .plain)
        super.init(frame: CGRect(origin: .zero, size: Scene.size))
        wantsLayer = true
        primary.keyEquivalent = "\r"
        secondary.keyEquivalent = other == nil || middle is Trial ? "" : "\u{1b}"  // while she listens, Escape stops her
        secondary.isHidden = other == nil
        for view in [self.title, self.text, middle, primary, secondary].compactMap({ $0 }) { addSubview(view) }
    }
    required init?(coder: NSCoder) { nil }

    func arrange(top: CGFloat) {
        let mid = Scene.size.width / 2
        title.frame = CGRect(x: 60, y: top, width: 600, height: 38)
        text.frame = CGRect(x: mid - 230, y: top + 44, width: 460, height: 42)
        if let middle { middle.frame.origin = CGPoint(x: mid - middle.frame.width / 2, y: top + (middle is Trial ? 74 : middle is KeyRow ? 82 : 100)) }
        let width = max(primary.fitting, 180)
        primary.place = CGRect(x: mid - width / 2, y: 388, width: width, height: 52)
        // Beside the main button, so that the page keeps its height.
        secondary.place = CGRect(x: middle is Trial ? mid - secondary.fitting / 2 : mid + width / 2 + 10, y: 390, width: secondary.fitting, height: 42)
    }

    func step(_ dt: Double) { (middle as? Figure)?.step(dt) }

    func slide(from: CGFloat, to: CGFloat, opacity: (Float, Float), _ duration: Double, delay: Double) {
        let move = CABasicAnimation(keyPath: "transform.translation.x"), fade = CABasicAnimation(keyPath: "opacity")
        (move.fromValue, move.toValue, fade.fromValue, fade.toValue) = (from, to, opacity.0, opacity.1)
        for a in [move, fade] {
            (a.duration, a.beginTime, a.fillMode, a.isRemovedOnCompletion) = (duration, CACurrentMediaTime() + delay, .both, opacity.1 == 1)
            a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            layer?.add(a, forKey: a.keyPath)
        }
    }

    static func tick(in r: CGRect, _ width: CGFloat, _ color: NSColor = .white) {
        let p = NSBezierPath()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.line(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY - r.height * 0.12))
        p.line(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12))
        (p.lineWidth, p.lineCapStyle, p.lineJoinStyle) = (width, .round, .round)
        color.setStroke()
        p.stroke()
    }
}

@MainActor final class Pill: Press {
    enum Kind { case primary, block, plain }
    private let kind: Kind, size: CGFloat

    init(_ title: String, _ kind: Kind, size: CGFloat = 15) {
        (self.kind, self.size) = (kind, size)
        super.init(title)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }

    var fitting: CGFloat { ceil((title as NSString).size(withAttributes: [.font: font_]).width) + (kind == .primary ? size * 3.6 : 28) }
    private var font_: NSFont { Sky.round(size, kind == .primary ? .semibold : .medium) }
    override var radius: CGFloat { size * 1.05 }
    override var sparks: Bool { kind == .primary }

    /// The button itself says thank you, and stays down.
    func done(_ words: String) {
        title = words
        setAccessibilityLabel(words)
        silent = true
        stuck = true
        needsDisplay = true
    }

    override func paint(_ r: CGRect, _ depth: CGFloat) {
        var face = r.offsetBy(dx: 0, dy: depth)
        if kind != .plain { face = Block.paint(r, radius, kind == .primary ? Block.blue : Block.plain, depth, tall: size * 0.6, lift: inside) }
        else if inside { Sky.box(face, radius, Sky.line.withAlphaComponent(0.25), stroke: nil) }
        let text = NSAttributedString(string: title, attributes: [.font: font_, .foregroundColor: kind == .plain ? Sky.soft : kind == .block ? Sky.ink : .white])
        text.draw(at: CGPoint(x: face.midX - text.size().width / 2, y: face.midY - text.size().height / 2))
    }
}

// MARK: Little pictures

/// A small loop that shows what a permission is for.
@MainActor final class Figure: Flipped {
    enum Kind { case voice, typing, names }
    private let kind: Kind
    private var t = 0.0

    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame: CGRect(x: 0, y: 0, width: 420, height: 64))
        t = Motion.reduced ? 3 : 0
    }
    required init?(coder: NSCoder) { nil }

    func step(_ dt: Double) { if !Motion.reduced { t += dt; needsDisplay = true } }

    static func ramp(_ t: Double, _ from: Double, _ to: Double) -> CGFloat {
        let u = CGFloat(min(max((t - from) / (to - from), 0), 1))
        return u * u * (3 - 2 * u)
    }

    override func draw(_: NSRect) {
        switch kind {
        case .voice:
            for i in 0..<27 {
                let x = Double(i) - 13, swell = exp(-x * x / 60)
                let h = 6 + 40 * swell * abs(sin(t * 2.1 + x * 0.5) * 0.6 + sin(t * 3.7 - x * 0.9) * 0.4)
                Sky.box(CGRect(x: 210 + x * 10 - 2.5, y: 32 - h / 2, width: 5, height: h), 2.5, Sky.blue.withAlphaComponent(0.30 + 0.65 * swell), stroke: nil)
            }
        case .typing:
            let u = t.truncatingRemainder(dividingBy: 5), down = u > 0.5 && u < 2.1
            KeyCap.paint(CGRect(x: 40, y: 5, width: 64, height: 54), Welcome.key, chosen: down, Self.ramp(u, 0.45, 0.52) - Self.ramp(u, 2.1, 2.2), small: true)
            let field = CGRect(x: 122, y: 10, width: 258, height: 44)
            Sky.box(field, 11, Sky.card, stroke: down ? Sky.blue : Sky.line, width: down ? 1.5 : 1)
            let words = ["See", "you", "at", "ten,", "Maria."], font = NSFont.systemFont(ofSize: 16)
            var x = field.minX + 16
            for (i, word) in words.enumerated() {
                let shown = Self.ramp(u, 2.3 + Double(i) * 0.09, 2.5 + Double(i) * 0.09) * (1 - Self.ramp(u, 4.6, 4.9))
                if shown > 0 { Sky.write(word, font, Sky.ink, at: CGPoint(x: x, y: field.minY + 12 + 5 * (1 - shown)), alpha: shown) }
                if shown > 0.3 { x += (word as NSString).size(withAttributes: [.font: font]).width + 4.5 }
            }
            if sin(t * 6) > -0.3 { Sky.box(CGRect(x: x, y: field.minY + 12, width: 2, height: 20), 1, Sky.blue, stroke: nil) }
        case .names:
            let u = t.truncatingRemainder(dividingBy: 5), right = Self.ramp(u, 1.7, 2.0) * (1 - Self.ramp(u, 4.7, 5))
            let font = NSFont.systemFont(ofSize: 16), bold = NSFont.systemFont(ofSize: 16, weight: .semibold)
            // Left: what is on the screen. Right: what she writes.
            Sky.box(CGRect(x: 8, y: 6, width: 168, height: 52), 11, Sky.card.withAlphaComponent(0.7))
            Sky.box(CGRect(x: 20, y: 17, width: 30, height: 30), 15, Sky.mix(0xFFB9A8, 0xC47B6B), stroke: nil)
            Sky.write("S", Sky.round(15, .semibold), .white, at: CGPoint(x: 35, y: 22), centred: true)
            let look = Self.ramp(u, 0.8, 1.1) * (1 - Self.ramp(u, 2.2, 2.5))
            Sky.box(CGRect(x: 56, y: 20, width: 70, height: 24), 6, Sky.blue.withAlphaComponent(0.22 * look), stroke: nil)
            Sky.write("Siobhán", bold, Sky.ink, at: CGPoint(x: 60, y: 22))
            Sky.write("→", Sky.round(18, .medium), Sky.soft, at: CGPoint(x: 194, y: 20), centred: true)
            Sky.box(CGRect(x: 212, y: 6, width: 200, height: 52), 11, Sky.card)
            Sky.write("Lunch with", font, Sky.ink, at: CGPoint(x: 226, y: 22))
            let x = 226 + ("Lunch with " as NSString).size(withAttributes: [.font: font]).width
            Sky.write("Shivon", font, Sky.soft, at: CGPoint(x: x, y: 22 - 8 * right), alpha: 1 - right)
            Sky.write("Siobhán", bold, Sky.accent, at: CGPoint(x: x, y: 22 + 8 * (1 - right)), alpha: right)
        }
    }

    override func isAccessibilityElement() -> Bool { false }
}

// MARK: Keys

@MainActor final class KeyCap: Press {
    let key: Keys.Key
    var chosen = false { didSet { needsDisplay = true; setAccessibilityValue(chosen ? 1 : 0) } }

    private let small: Bool

    init(_ key: Keys.Key, small: Bool = false) {
        (self.key, self.small) = (key, small)
        super.init("")
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(Self.parts(key).word)
    }
    required init?(coder: NSCoder) { nil }

    static func parts(_ key: Keys.Key) -> (symbol: String, word: String) {
        ["rightCommand": ("⌘", "right command"), "rightOption": ("⌥", "right option"), "rightControl": ("⌃", "right control"), "fn": ("fn", "globe")][key.rawValue] ?? ("⌨", key.rawValue)
    }
    static func name(_ key: Keys.Key) -> String { key.rawValue == "fn" ? "fn" : "right " + parts(key).symbol }

    override func paint(_ r: CGRect, _ depth: CGFloat) { Self.paint(r, key, chosen: chosen, depth, small: small, lift: inside) }

    static func paint(_ r: CGRect, _ key: Keys.Key, chosen: Bool, _ depth: CGFloat, small: Bool, lift: Bool = false) {
        let look = chosen ? Block.blue : Block.plain, face = Block.paint(r, small ? 11 : 14, look, depth, tall: small ? 7 : 11, lift: lift)
        let (symbol, word) = parts(key)
        Sky.write(symbol, Sky.round(small ? 16 : 23, .medium), look.ink, at: CGPoint(x: face.midX, y: face.minY + (small ? 4 : 8)), centred: true)
        Sky.write(small && key != .fn ? "right" : word, .systemFont(ofSize: small ? 10 : 11.5, weight: .medium), chosen ? look.ink.withAlphaComponent(0.88) : Sky.soft, at: CGPoint(x: face.midX, y: face.maxY - (small ? 17 : 24)), centred: true)
    }
}

@MainActor final class KeyRow: Flipped {
    var chosen = Keys.Key.rightCommand { didSet { for cap in caps { cap.chosen = cap.key == chosen } } }
    var held: Keys.Key? { didSet { for cap in caps { cap.stuck = cap.key == held } } }
    private let caps: [KeyCap]

    init(small: Bool = false, pick: @escaping (Keys.Key) -> Void) {
        caps = Keys.Key.allCases.sorted { a, _ in a == .rightCommand }.map { KeyCap($0, small: small) }
        let size = small ? CGSize(width: 69, height: 56) : CGSize(width: 112, height: 80), gap: CGFloat = small ? 8 : 14
        super.init(frame: CGRect(x: 0, y: 0, width: CGFloat(caps.count) * (size.width + gap) - gap, height: size.height))
        for (i, cap) in caps.enumerated() {
            cap.place = CGRect(origin: CGPoint(x: CGFloat(i) * (size.width + gap), y: 0), size: size)
            cap.pressed = { pick(cap.key) }
            addSubview(cap)
        }
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Key to hold while you talk")
    }
    required init?(coder: NSCoder) { nil }
}

// MARK: Trying it

/// A sentence to read and a field where it lands. While the model is on its way, how far it is.
@MainActor final class Trial: Flipped {
    let field = NSTextView(frame: CGRect(x: 18, y: 62, width: 366, height: 56))
    var waiting: Double? { didSet { field.isEditable = waiting == nil; field.isHidden = waiting != nil; needsDisplay = true } }
    var listening = false { didSet { needsDisplay = true } }
    var landed = false { didSet { field.isEditable = false; needsDisplay = true } }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 480, height: 132))
        field.font = .systemFont(ofSize: 18)
        field.textColor = Sky.ink
        field.insertionPointColor = Sky.blue
        field.drawsBackground = false
        field.isRichText = false
        field.textContainerInset = .zero
        field.setAccessibilityLabel("Your first sentence lands here")
        addSubview(field)
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_: NSRect) {
        if !landed { Sky.write("“Um, let’s have lunch on Thursday at noon.”", Sky.round(17, .medium), Sky.ink, at: CGPoint(x: bounds.midX, y: 6), centred: true, alpha: waiting == nil ? 1 : 0.45) }
        let box = CGRect(x: 0, y: 44, width: 480, height: 88)
        if listening { Sky.box(box, 16, Sky.blue.withAlphaComponent(0.25), stroke: nil) }
        Sky.box(box.insetBy(dx: 3, dy: 3), 14, Sky.card, stroke: landed || listening ? Sky.accent : Sky.line, width: landed || listening ? 2 : 1)
        guard let waiting else {
            // The key to hold, going down when they press it.
            if !landed { KeyCap.paint(CGRect(x: 398, y: 61, width: 64, height: 54), Welcome.key, chosen: listening, listening ? 1 : 0, small: true) }
            return
        }
        Sky.write("\(Int(waiting * 100))%", Sky.round(17, .semibold), Sky.ink, at: CGPoint(x: 240, y: 62), centred: true)
        Sky.box(CGRect(x: 60, y: 96, width: 360, height: 8), 4, Sky.line, stroke: nil)
        Sky.box(CGRect(x: 60, y: 96, width: max(360 * waiting, 8), height: 8), 4, Sky.blue, stroke: nil)
    }
}
