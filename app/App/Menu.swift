import AppKit

/// The cloud in the menu bar. A click brings out her panel: the key, the switches, the last dictation, quit.
@MainActor final class Menu: NSObject, NSWindowDelegate {
    /// What she is busy with before she can take dictation. Nil when she can.
    var status: String? = "Starting…" { didSet { if (status == nil) != (oldValue == nil) { card?.build() } else { card?.greet() } } }
    /// The newer version there is, and what to do when they want it.
    var update: String? { didSet { if update != oldValue { card?.build() } } }
    var onUpdate: (() -> Void)?, onKeyboard: (() -> Void)?, onHelp: ((Permissions) -> Void)?
    /// The last thing she typed, in case it went to the wrong place. Kept in memory only.
    var last = ""
    /// Whether to show what was heard while they talk.
    static var words: Bool {
        get { UserDefaults.standard.object(forKey: "words") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "words") }
    }
    /// The tests look at the panel where nobody sees it, and put nothing in the menu bar.
    static var offScreen = false

    private(set) var window: NSPanel?
    private var card: MenuCard? { window?.contentView as? MenuCard }
    private let item = offScreen ? nil : NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var clicks: Any?

    override init() {
        super.init()
        guard let button = item?.button else { return }
        button.image = Self.glyph
        (button.target, button.action) = (self, #selector(clicked))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    /// Kite's silhouette, tinted by the menu bar.
    private static let glyph: NSImage = {
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            for r in [NSRect(x: 1.5, y: 3, width: 8, height: 7.6), NSRect(x: 12.3, y: 3, width: 8.2, height: 8), NSRect(x: 4.6, y: 6, width: 8.8, height: 8.8), NSRect(x: 10.2, y: 6, width: 7.4, height: 7.4)] {
                NSBezierPath(ovalIn: r).fill()
            }
            NSBezierPath(roundedRect: NSRect(x: 2.2, y: 3, width: 17.6, height: 6.4), xRadius: 3.2, yRadius: 3.2).fill()
            NSGraphicsContext.current?.compositingOperation = .clear
            for x in [7.2, 12.8] { NSBezierPath(ovalIn: NSRect(x: x, y: 5.8, width: 2, height: 2.8)).fill() }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Kite"
        return image
    }()

    // MARK: Coming and going

    @objc private func clicked() {
        guard window == nil else { Sound.shut.play(); return close() }
        Sound.open.play()
        open()
    }

    func open() {
        guard window == nil else { return }
        let panel = Sheet(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow, panel.isReleasedWhenClosed) = (false, .clear, false, false)
        (panel.level, panel.collectionBehavior) = (.popUpMenu, [.canJoinAllSpaces, .fullScreenAuxiliary, .transient])
        panel.title = "Kite"
        panel.delegate = self
        panel.contentView = MenuCard(self)
        window = panel
        card?.build()
        panel.makeKeyAndOrderFront(nil)
        card?.unfold(from: icon.midX - panel.frame.minX)
        light(true)
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.left() } }
    }

    func close() {
        guard let panel = window else { return }
        window = nil
        clicks.map(NSEvent.removeMonitor)
        clicks = nil
        light(false)
        panel.delegate = nil
        panel.orderOut(nil)    // at once: the keyboard goes back to the app below
    }

    /// A click on the icon itself is `clicked`; anything else elsewhere puts the panel away.
    private func left() { if !Self.offScreen, !icon.contains(NSEvent.mouseLocation) { close() } }
    func windowDidResignKey(_: Notification) { left() }

    /// AppKit takes the light off again when the mouse button comes up.
    private func light(_ on: Bool) { DispatchQueue.main.async { [weak self] in self?.item?.button?.highlight(on) } }

    // MARK: Where

    private var icon: CGRect {
        if let frame = item?.button?.window?.frame, NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) { return frame }
        let screen = NSScreen.main?.frame ?? .zero    // no room for it beside the notch
        return CGRect(x: screen.maxX - 200, y: screen.maxY - 24, width: 24, height: 24)
    }

    /// Hangs the panel under the icon, inside the screen.
    func place(_ size: CGSize) {
        guard let window else { return }
        let icon = icon, screen = NSScreen.screens.first { $0.frame.intersects(icon) }, room = screen?.visibleFrame ?? .zero, edge = MenuCard.margin
        let x = min(max(icon.midX - size.width / 2, room.minX - edge + 8), room.maxX + edge - 8 - size.width), top = min(icon.minY, room.maxY) - 6 + edge
        window.setFrame(CGRect(x: Self.offScreen ? (NSScreen.screens.map(\.frame.minX).min() ?? 0) + 1 - size.width : x, y: top - size.height, width: size.width, height: size.height), display: true)
    }

    private final class Sheet: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_: Any?) { (delegate as? Menu)?.close() }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if super.performKeyEquivalent(with: event) { return true }
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return false }
            switch event.charactersIgnoringModifiers {
            case "q": NSApp.terminate(nil)
            case "w": cancelOperation(nil)
            // There is no menu with these to do it.
            case "v": return NSApp.sendAction(#selector(NSText.paste), to: nil, from: self)
            case "c": return NSApp.sendAction(#selector(NSText.copy), to: nil, from: self)
            case "x": return NSApp.sendAction(#selector(NSText.cut), to: nil, from: self)
            case "a": return NSApp.sendAction(#selector(NSText.selectAll), to: nil, from: self)
            default: return false
            }
            return true
        }
        /// The shadow may hang over the edge of the screen.
        override func constrainFrameRect(_ frame: NSRect, to _: NSScreen?) -> NSRect { frame }
    }
}

extension Permissions {
    var title: String { self == .screen ? "Screen Recording" : rawValue }
}

extension Keys.Key {
    var title: String {
        switch self {
        case .rightOption: "right ⌥"
        case .rightCommand: "right ⌘"
        case .rightControl: "right ⌃"
        case .fn: "fn"
        }
    }
}
