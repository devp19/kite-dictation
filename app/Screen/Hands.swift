import AppKit
@preconcurrency import ApplicationServices
import Carbon

/// Reads the selection from, and types into, whatever app has focus.
actor Hands {
    enum Failure: Error { case noAccess, secureField }

    private static let shared = Hands()
    /// The user's clipboard while our text is on it, and the change count that proves nobody else wrote since.
    private var borrowed: (items: [NSPasteboardItem], count: Int)?
    /// What was typed last, where and when.
    private var last: (text: String, field: AXUIElement?, app: pid_t?, at: TimeInterval)?

    /// `copying` allows a Cmd-C when the app does not support Accessibility; the clipboard is put back.
    static func selectedText(copying: Bool = false) async -> String? { await shared.selection(copying) }
    /// Pastes at the cursor, made to fit what is around it, and returns what it became. The clipboard is restored shortly after.
    static func insert(_ text: String) async throws -> String {
        let text = await shared.fitted(text)
        try await shared.paste(text)
        return text
    }
    /// Waits half a minute for them to put a name right in what was just `typed`. Ends early when they dictate on.
    static func corrections(of typed: String, _ found: @MainActor ([String]) -> Void) async {
        if let field = await shared.last?.field, readable(field) { await watch(field, typed, found) }
    }

    private func selection(_ copying: Bool) async -> String? {
        guard AXIsProcessTrusted() else { return nil }
        if let focus = focused(), let text = Self.attribute(focus, kAXSelectedTextAttribute) as? String {
            return text.isEmpty ? nil : text
        }
        let board = NSPasteboard.general
        guard copying, borrowed == nil, !inSecureField(), let items = Self.save(board) else { return nil }
        let before = board.changeCount
        await press("c")
        for _ in 0..<20 where board.changeCount == before { try? await Task.sleep(for: .milliseconds(10)) }
        guard board.changeCount != before else { return nil }
        let count = board.changeCount, text = board.string(forType: .string)
        Self.restore(items, to: board, ifStill: count)
        return text
    }

    private func paste(_ text: String) async throws {
        guard AXIsProcessTrusted() else { throw Failure.noAccess }
        guard !inSecureField() else { throw Failure.secureField }
        let board = NSPasteboard.general
        // Two quick inserts: the clipboard still holds our previous text, so keep the older original.
        let items = borrowed.flatMap { $0.count == board.changeCount ? $0.items : nil } ?? Self.save(board, partial: true) ?? []
        let count = Self.put(text, on: board)
        borrowed = (items, count)
        let field = focused(), app = field.flatMap(Self.owner)
        await press("v")
        last = (text, field, app, ProcessInfo.processInfo.systemUptime)
        Task {
            try? await Task.sleep(for: .milliseconds(500))  // the app reads the clipboard in its own time
            guard borrowed?.count == count else { return }
            borrowed = nil
            Self.restore(items, to: board, ifStill: count)
        }
    }

    // MARK: What is around the cursor

    /// They show the whole screen as one text, and the cursor anywhere.
    private static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty",
        "com.github.wez.wezterm", "co.zeit.hyper",
    ]

    private func fitted(_ text: String) -> String {
        let field = focused()
        var (before, after) = field.flatMap { Self.readable($0) ? Self.around($0) : nil } ?? ("", "")
        // Where nothing can be read, there is still what she typed herself, as long as they touched nothing since.
        if before.isEmpty, let last, last.app == field.flatMap(Self.owner), Self.untouched(since: last.at) { (before, after) = (last.text, "") }
        return Self.take(kite_fit(text, before, after))
    }

    /// A few lines before and after the cursor, or the selection. Nil where the app does not say.
    static func around(_ field: AXUIElement) -> (before: String, after: String)? {
        guard let (cursor, length) = cursor(field), let before = string(field, cursor.lowerBound - 200, 200), let after = string(field, cursor.upperBound, min(100, length - cursor.upperBound)) else { return nil }
        return (before, after)
    }

    static func watch(_ field: AXUIElement, _ typed: String, _ found: @MainActor ([String]) -> Void) async {
        var before = "", read = ""
        for _ in 0..<30 {
            let over = (try? await Task.sleep(for: .seconds(1))) == nil
            var now = ""
            if let (cursor, length) = cursor(field) { now = length < 10_000 ? string(field, 0, length) ?? "" : string(field, cursor.lowerBound - 5000, 10_000) ?? "" }
            // Looked at when they stop writing, send it or dictate on.
            let gone = now.isEmpty, text = gone ? before : now
            if gone || over || now == before, text != read {
                read = text
                let names = take(kite_learn(typed, text)).split(separator: "\n").map(String.init)
                if !names.isEmpty { await found(names) }
            }
            if gone || over { return }
            before = now
        }
    }

    private static func take(_ text: UnsafeMutablePointer<CChar>?) -> String {
        defer { kite_text_free(text) }
        return text.map { String(cString: $0) } ?? ""
    }

    private static func owner(_ field: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(field, &pid) == .success ? pid : nil
    }

    private static func readable(_ field: AXUIElement) -> Bool {
        let app = owner(field).flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier } ?? ""
        return !terminals.contains(app) && !Context.secret.contains(app) && attribute(field, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole
    }

    /// No key and no click since. Ours, the paste itself, came just before.
    private static func untouched(since: TimeInterval) -> Bool {
        let idle = [CGEventType.keyDown, .leftMouseDown, .rightMouseDown].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
        return idle > ProcessInfo.processInfo.systemUptime - since - 0.3
    }

    /// Where the cursor is, or what is selected, and how long the whole text is.
    private static func cursor(_ field: AXUIElement) -> (Range<Int>, Int)? {
        var range = CFRange()
        guard let v = attribute(field, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, .cfRange, &range),
              let length = attribute(field, kAXNumberOfCharactersAttribute) as? Int ?? (attribute(field, kAXValueAttribute) as? String)?.utf16.count,
              range.location >= 0, range.length >= 0, range.location <= length, range.length <= length - range.location else { return nil }
        return (range.location..<range.location + range.length, length)
    }

    /// `from` may lie before the beginning.
    private static func string(_ field: AXUIElement, _ from: Int, _ count: Int) -> String? {
        var range = CFRange(location: max(from, 0), length: count + min(from, 0)), part: CFTypeRef?
        guard range.length > 0 else { return "" }
        if let r = AXValueCreate(.cfRange, &range), AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString, r, &part) == .success,
           let text = part as? String { return text }
        guard let all = attribute(field, kAXValueAttribute) as? NSString, range.location < all.length else { return nil }
        return all.substring(with: NSRange(location: range.location, length: min(range.length, all.length - range.location)))
    }

    // MARK: Clipboard

    /// A deep copy of every item and type. Nil if something (a file promise) cannot be copied, unless `partial`.
    static func save(_ board: NSPasteboard, partial: Bool = false) -> [NSPasteboardItem]? {
        var copies: [NSPasteboardItem] = []
        for item in board.pasteboardItems ?? [] {
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) } else if !partial { return nil }
            }
            copies.append(copy)
        }
        return copies
    }

    /// Writes text flagged so clipboard managers skip it and it does not sync to other devices.
    static func put(_ text: String, on board: NSPasteboard) -> Int {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        for flag in ["TransientType", "ConcealedType", "AutoGeneratedType"] {
            item.setData(Data(), forType: .init("org.nspasteboard." + flag))
        }
        board.prepareForNewContents(with: .currentHostOnly)
        board.writeObjects([item])
        return board.changeCount
    }

    @discardableResult static func restore(_ items: [NSPasteboardItem], to board: NSPasteboard, ifStill count: Int) -> Bool {
        guard board.changeCount == count else { return false }
        board.clearContents()
        return items.isEmpty || board.writeObjects(items)
    }

    // MARK: Focus and keys

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func focused() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)  // process-wide default
        guard let focus = Self.attribute(system, kAXFocusedUIElementAttribute), CFGetTypeID(focus) == AXUIElementGetTypeID() else { return nil }
        return (focus as! AXUIElement)
    }

    private func inSecureField() -> Bool {
        if IsSecureEventInputEnabled() { return true }
        return focused().flatMap { Self.attribute($0, kAXSubroleAttribute) as? String } == kAXSecureTextFieldSubrole
    }

    private func press(_ letter: Character) async {
        tap(await MainActor.run { Self.keyCode(for: letter) }, .maskCommand)
    }

    private func tap(_ code: CGKeyCode, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cgSessionEventTap)
        }
    }

    /// Where the letter sits on the current layout while Command is down (V is elsewhere on Dvorak).
    @MainActor static func keyCode(for letter: Character) -> CGKeyCode {
        let usual: CGKeyCode = letter == "c" ? 8 : 9
        guard let layout = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let raw = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return usual }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            let keys = bytes.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
            return ([usual] + (0..<50)).first { code in
                var dead: UInt32 = 0, length = 0, out: UniChar = 0
                UCKeyTranslate(keys, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 1, &length, &out)
                return length == 1 && out == letter.utf16.first
            } ?? usual
        }
    }
}
