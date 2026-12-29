import AppKit
import os

/// Everything Kite puts on screen. Main thread only; never takes focus.
@MainActor final class Stage: NSObject {
    enum Mode { case idle, listening, writing }

    /// Keeps our windows out of screenshots. Set before creating a Stage.
    static var hiddenFromCapture = true

    var mode = Mode.idle {
        didSet {
            guard mode != oldValue else { return }
            if oldValue == .idle, !presence.panel.isVisible { move(to: Self.pointerScreen) }
            presence.mode = mode
            wake()
        }
    }
    var level: Float = 0 { didSet { if level != oldValue { presence.level = CGFloat(min(max(level, 0), 1)); wake() } } }
    var label: String? { didSet { if label != oldValue { presence.label = label; wake() } } }
    var icon: NSImage? { didSet { if icon !== oldValue { presence.icon = icon } } }
    /// The stop button in the status pill.
    var onStop: (() -> Void)? { didSet { presence.onStop = onStop } }

    let presence = Presence()
    private var screen: NSScreen?
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(desktopChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    /// Plays the startup animation. Anything the user does cuts it short.
    func start() {
        move(to: Self.pointerScreen)
        presence.start()
        wake()
    }

    func caption(_ text: String?, quoted: Bool = true) {
        presence.captionOnDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if text != nil, screen == nil || !presence.panel.isVisible { move(to: Self.pointerScreen) }
        presence.caption(text, quoted: quoted)
        wake()
    }

    // MARK: Screens and time

    private static var pointerScreen: NSScreen {
        NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func move(to screen: NSScreen) {
        presence.move(to: screen)
        guard screen != self.screen || link == nil else { return }
        self.screen = screen
        link?.invalidate()
        let link = screen.displayLink(target: self, selector: #selector(tick))
        let fps = Float(screen.maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, fps), maximum: fps, preferred: fps)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func screensChanged() {
        guard screen != nil else { return }
        link?.invalidate()
        link = nil
        move(to: NSScreen.screens.first { $0 == screen } ?? Self.pointerScreen)
        wake()
    }

    /// She comes along when they go to another desktop while they talk.
    @objc private func desktopChanged() { if presence.panel.isVisible { presence.panel.show() } }

    @objc private func motionChanged() { Motion.reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func wake() {
        if link == nil { move(to: Self.pointerScreen) }
        guard let link, link.isPaused else { return }
        last = 0
        link.isPaused = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let dt = last == 0 ? link.duration : min(now - last, 0.05)
        last = now
        Motion.still {
            if !presence.step(now, dt) { link.isPaused = true }
        }
    }
}

/// The one easing Kite uses for sizes, plus the few Core Animation helpers everything shares.
@MainActor enum Motion {
    static var reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    /// Moves `v` toward `target`; returns whether it is still on its way.
    static func chase(_ v: inout CGFloat, _ target: CGFloat, _ dt: Double, tau: Double = 0.088, within: CGFloat = 0.1) -> Bool {
        if v == target { return false }
        v += (target - v) * (1 - exp(-dt / tau))
        if abs(target - v) < within { v = target }
        return true
    }

    /// For layers whose contents or children change outside `still`: Core Animation would crossfade them.
    static let abrupt: [String: any CAAction] = ["contents": NSNull(), "sublayers": NSNull()]

    /// Runs layer changes without implicit animation.
    static func still(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }
}

@MainActor extension CALayer {
    /// Animates from what is on screen now; the render server does the work.
    func animate(_ key: String, from start: Any? = nil, to value: Any, _ duration: Double = 0.12) {
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = start ?? presentation()?.value(forKeyPath: key) ?? self.value(forKeyPath: key)
        a.toValue = value
        a.duration = duration
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        Motion.still { setValue(value, forKeyPath: key) }
        add(a, forKey: key)
    }
}

/// A transparent window above everything, with a top-left-origin layer to draw in.
@MainActor final class Panel: NSPanel {
    let content = CALayer()

    init(view: NSView = NSView(), clickable: Bool = false) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        animationBehavior = .none
        if Stage.hiddenFromCapture { sharingType = .none }
        // Left untouched when clickable: AppKit then lets clicks on transparent pixels fall through.
        if !clickable { ignoresMouseEvents = true }
        content.isGeometryFlipped = true
        view.layer = CALayer()
        view.wantsLayer = true
        view.layer?.addSublayer(content)
        contentView = view
    }

    func place(_ frame: CGRect) {
        guard frame != self.frame else { return }
        setFrame(frame, display: false)
        Motion.still { content.frame = CGRect(origin: .zero, size: frame.size) }
    }

    /// Brings it up on the desktop in front. While Kite runs, macOS can lose track of a window that belongs on every desktop: it then
    /// comes up on another one, where nobody looks, until it is told again. It only listens if the two changes are a moment apart.
    func show() {
        orderFrontRegardless()
        guard !isOnActiveSpace, !mending else { return }
        log.notice("not on the desktop in front, put back")
        let all = collectionBehavior
        mending = true
        collectionBehavior = []
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [self] in
            collectionBehavior = all
            mending = false
            if isVisible { orderFrontRegardless() }
        }
    }
    private(set) var mending = false
    private let log = Logger(subsystem: "io.github.devp19.kite", category: "overlay")

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}
