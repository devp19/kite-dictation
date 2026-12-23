import AppKit
import ServiceManagement

/// The menu bar item: status, keys, permissions, quit.
@MainActor final class Menu: NSObject, NSMenuDelegate {
    var status = "Starting…", onHelp: ((Permissions) -> Void)?
    /// The newer version there is, and what to do when they want it.
    var update: String?, onUpdate: (() -> Void)?
    /// The last thing she typed, in case it went to the wrong place. Kept in memory only.
    var last = ""
    /// Whether to show what was heard while they talk.
    static var words: Bool {
        get { UserDefaults.standard.object(forKey: "words") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "words") }
    }
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    override init() {
        super.init()
        item.button?.image = Self.glyph
        item.menu = NSMenu()
        item.menu?.delegate = self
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

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        if let update { add("Update Kite to \(update)", to: menu) { [weak self] in self?.onUpdate?() } }
        for permission in Permissions.allCases where !permission.granted {
            add("Allow \(permission.title)…", to: menu) { [weak self] in self?.onHelp?(permission) }
        }
        menu.addItem(.separator())
        for key in Keys.Key.allCases {
            add("Hold \(key.title) to talk", to: menu) { UserDefaults.standard.set(key.rawValue, forKey: "dictateKey") }.state = Keys.key == key ? .on : .off
        }
        menu.addItem(.separator())
        if !last.isEmpty {
            add("Copy last dictation", to: menu) { [last] in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(last, forType: .string)
            }
        }
        add("Show words while I talk", to: menu) { Self.words.toggle() }.state = Self.words ? .on : .off
        let login = SMAppService.mainApp, on = login.status == .enabled
        add("Open at login", to: menu) { try? on ? login.unregister() : login.register() }.state = on ? .on : .off
        add("Look for updates", to: menu) { Update.wanted.toggle() }.state = Update.wanted ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Kite", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @discardableResult private func add(_ title: String, to menu: NSMenu, _ run: @escaping () -> Void) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: #selector(fire), keyEquivalent: "")
        item.target = self
        item.representedObject = run
        return item
    }

    @objc private func fire(_ sender: NSMenuItem) { (sender.representedObject as? () -> Void)?() }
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
