import AppKit
import ApplicationServices
import Carbon

/// The names on screen, so that they can be spelled the way they are there.
/// Read when the key goes down, used once, never kept or logged.
enum Context {
    /// Never looked into: what is on screen there is secret.
    static let secret: Set<String> = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent",
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.dashlane.dashlanephonefinal",
        "com.lastpass.LastPass", "me.proton.pass.electron", "in.sinew.Enpass-Desktop",
    ]
    private static let most = 300

    /// Names, products, handles and rare words in the front window, those near the cursor first, after the ones they taught her.
    /// Accessibility gets `limit`. Only an app that says next to nothing there is read from its picture, which takes longer.
    static func terms(within limit: Duration = .milliseconds(150)) async -> [String] {
        let own = Names.own
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
              !secret.contains(app.bundleIdentifier ?? ""), !IsSecureEventInputEnabled() else { return own }
        return await terms(in: app.processIdentifier, called: app.localizedName, own: own, within: limit)
    }

    static func terms(in pid: pid_t, called name: String?, own: [String] = [], within limit: Duration = .milliseconds(150), wake: Bool = true) async -> [String] {
        let page = await read(pid, within: limit, wake: wake)
        if page.isSecret { return own }
        var lines = page.lines
        if page.saysLittle { lines += await Eyes.read(windowOf: pid) }
        if let name { lines.append(name) }
        let known = Set(own.map { $0.lowercased() })
        // Only the first hundred are listened for: a long list of their own must not leave out what is on screen.
        return Array(own.prefix(50)) + pick(lines).filter { !known.contains($0.lowercased()) }.prefix(most) + own.dropFirst(50)
    }

    /// The names in the other windows they can see now, those on top first: the page next to the letter they are writing.
    /// Read through Accessibility alone, after the front window, while they talk.
    static func beside(_ known: [String]) async -> [String] {
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication, !secret.contains(front.bundleIdentifier ?? ""), !IsSecureEventInputEnabled() else { return [] }
        let all = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w -> (pid_t, CGRect)? in
            guard w[kCGWindowLayer as String] as? Int == 0, w[kCGWindowAlpha as String] as? Double ?? 1 > 0, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return (pid, r)
        }
        var lines: [String] = []
        for pid in visible(all).filter({ $0 != front.processIdentifier && $0 != getpid() && !secret.contains(NSRunningApplication(processIdentifier: $0)?.bundleIdentifier ?? "") }).prefix(3) {
            let page = await read(pid, within: .milliseconds(150), wake: false)
            if !page.isSecret { lines += page.lines }
        }
        let known = Set(known.map { $0.lowercased() })
        return Array(pick(lines).filter { !known.contains($0.lowercased()) }.prefix(max(0, most - known.count)))
    }

    /// Whose windows can be seen, of `all` from the front to the back. One that only peeks out from under others does not count.
    static func visible(_ all: [(pid: pid_t, frame: CGRect)]) -> [pid_t] {
        var seen: [pid_t] = []
        for (i, window) in all.enumerated() where !seen.contains(window.pid) && window.frame.width > 200 && window.frame.height > 150 {
            let f = window.frame, parts: [CGFloat] = [1 / 6, 3 / 6, 5 / 6]
            var free = 0
            for x in parts { for y in parts {
                let point = CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y)
                if !all[..<i].contains(where: { $0.frame.contains(point) }) { free += 1 }
            } }
            if free > 2 { seen.append(window.pid) }
        }
        return seen
    }

    private static func read(_ pid: pid_t, within limit: Duration, wake: Bool) async -> WindowText {
        let page = WindowText()
        guard AXIsProcessTrusted() else { return page }
        let (done, signal) = AsyncStream<Void>.makeStream()
        let end = ContinuousClock.now + limit
        DispatchQueue.global(qos: .userInitiated).async { page.read(pid, until: end, wake: wake); signal.finish() }
        let timer = Task { try await Task.sleep(until: end); signal.finish() }   // an app that hangs must not hold us up
        for await _ in done {}
        timer.cancel()
        return page
    }

    // MARK: Which words are names?

    /// Whatever is not everyday English, best first: names and coined words, then unknown words in small letters.
    static func pick(_ lines: [String]) -> [String] {
        var names: [String] = [], rare: [String] = [], seen: Set<String> = [], small = 0
        func add(_ term: String, _ list: inout [String]) { if seen.insert(term.lowercased()).inserted { list.append(term) } }

        for line in lines {
            var run: [(word: String, ordinary: Bool)] = [], runStarts = true, fresh = true
            // "Grok Bot", "Visual Studio Code": capitals in a row belong together, from the first word that is no everyday word.
            func close() {
                defer { run = [] }
                guard run.count > 1 else { return }
                if let first = run.firstIndex(where: { !$0.ordinary }), run.count - first > 1 {
                    add(run[first..<min(run.count, first + 3)].map(\.word).joined(separator: " "), &names)
                } else if !runStarts, run.count < 4, run.allSatisfy(\.ordinary) {   // "on Hugging Face" in the middle of a sentence
                    add(run.map(\.word).joined(separator: " "), &names)
                }
            }
            let words = line.split(whereSeparator: \.isWhitespace).filter { !$0.contains("://") }
            for piece in words.flatMap({ $0.split(whereSeparator: { "/|,;:()[]{}<>\"“”=→•·".contains($0) }) }) {
                let word = trim(piece), clean = word.count == piece.count
                defer { fresh = piece.last.map { ".!?".contains($0) } ?? false }
                guard (2...40).contains(word.count), word.contains(where: \.isLetter), !looksRandom(word) else { close(); continue }
                let first = word.first!, plain = !word.contains(where: { !$0.isLetter && $0 != "'" && $0 != "’" && $0 != "-" })
                let shaped = word.dropFirst().contains(where: \.isUppercase) && word.contains(where: \.isLowercase) || !plain   // iPhone, Next.js, max_tokens
                let ordinary = !shaped && Self.ordinary(word)
                if first.isUppercase {
                    if run.isEmpty { runStarts = fresh || names.isEmpty && rare.isEmpty && small == 0 }
                    run.append((word, ordinary))
                    if !clean { close() }
                } else {
                    close()
                    small += 1
                }
                guard !ordinary, word.count > 2 else { continue }
                if first.isUppercase || shaped || piece.first == "@" { add(word, &names) } else if word.count > 3 { add(word, &rare) }
            }
            close()
        }
        // Many unknown words mean another language, not many names.
        return names + (rare.count * 4 < small ? rare : [])
    }

    private static func ordinary(_ word: String) -> Bool { word.split(separator: "-").allSatisfy { kite_ordinary(String($0)) } }

    private static func trim(_ s: Substring) -> String {
        var s = s.drop { !$0.isLetter && !$0.isNumber }
        while let last = s.last, !last.isLetter, !last.isNumber { s.removeLast() }
        for ending in ["'s", "’s"] where s.hasSuffix(ending) { s.removeLast(2) }
        return String(s)
    }

    /// Keys, hashes, addresses and times are not something anyone dictates, and keys are nobody's business.
    private static func looksRandom(_ word: String) -> Bool {
        if word.contains("@") || word.filter({ $0 == "." }).count > 2 { return true }
        var turns = 0, digits = 0, last: Bool?
        for c in word { let d = c.isNumber; if d { digits += 1 }; if let last, last != d { turns += 1 }; last = d }
        return turns > 3 || digits * 2 > word.count || word.count > 24 && digits > 0
    }
}

/// The text of one window through Accessibility. Filled on one thread, may be looked at from another before it is done.
private final class WindowText: @unchecked Sendable {
    private let lock = NSLock()
    private var found: [String] = [], secret = false, mute = true
    /// Nothing but the frame around its content.
    var saysLittle: Bool { lock.withLock { mute } }
    var lines: [String] { lock.withLock { found } }
    var isSecret: Bool { lock.withLock { secret } }

    private static let enough = 40_000   // characters
    private static let names = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXTitleAttribute, kAXDescriptionAttribute, "AXProtectedContent",
        kAXValueAttribute,
    ]
    private var isBrowser = false, sawPage = false
    private var count = 0, seen: Set<AXUIElement> = [], end = ContinuousClock.now
    private var late: Bool { ContinuousClock.now >= end || count > Self.enough }

    /// From the cursor outwards: the field with the cursor, what is next to it, and so on up to the whole window.
    func read(_ pid: pid_t, until end: ContinuousClock.Instant, wake: Bool) {
        self.end = end
        let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        isBrowser = Self.browsers.contains { id.hasPrefix($0) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        let focus = element(app, kAXFocusedUIElementAttribute)
        if let focus, value(focus, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return lock.withLock { secret = true } }
        guard let window = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute) else { return }
        let frame = rect(value(window, kAXPositionAttribute) as AnyObject?, value(window, kAXSizeAttribute) as AnyObject?) ?? .infinite
        add(value(window, kAXTitleAttribute) as? String)

        var inner = focus
        if let focus { walk([focus], frame) }
        while let here = inner, here != window, !late, let parent = element(here, kAXParentAttribute) {
            // The closest neighbours first.
            let all = children(parent, nil), at = all.firstIndex(of: here) ?? 0
            walk(all.indices.sorted { abs($0 - at) < abs($1 - at) }.map { all[$0] }, frame)
            inner = parent
        }
        walk([window], frame)
        if wake, saysLittle { Self.wake(app, pid, isBrowser) }
    }

    /// Breadth first, only what shows in the window.
    private func walk(_ start: [AXUIElement], _ frame: CGRect) {
        var queue = start.map { ($0, frame) }, next = 0
        while next < queue.count, !late {
            let (e, clip) = queue[next]
            next += 1
            guard seen.insert(e).inserted else { continue }
            var values: CFArray?
            // A text area may hold a whole book: its text is asked for separately.
            guard AXUIElementCopyMultipleAttributeValues(e, Self.names.dropLast() as CFArray, [], &values) == .success, let v = values as? [AnyObject],
                  v.count == Self.names.count - 1 else { continue }
            let role = v[0] as? String ?? "", box = rect(v[2], v[3])
            if v[1] as? String == kAXSecureTextFieldSubrole || v[6] as? Bool == true { continue }
            if let box, box.width > 0, box.height > 0, !box.intersects(clip) { continue }
            if role == "AXWebArea" { sawPage = true }
            add(v[4] as? String)
            add(v[5] as? String)
            switch role {
            case kAXStaticTextRole, kAXTextFieldRole, kAXComboBoxRole, kAXTextAreaRole: text(e)
            case kAXImageRole, kAXScrollBarRole, kAXMenuBarRole: continue
            default: break
            }
            let inside = role == kAXScrollAreaRole ? box.map(clip.intersection) ?? clip : clip
            queue += children(e, role).map { ($0, inside) }
        }
    }

    /// All of a short text, what is visible of a long one, and what is around the cursor.
    private func text(_ e: AXUIElement) {
        let length = value(e, kAXNumberOfCharactersAttribute) as? Int ?? 0
        guard length > 4000 else { return add(value(e, kAXValueAttribute) as? String) }
        for (name, before, most) in [(kAXSelectedTextRangeAttribute, 1000, 2000), (kAXVisibleCharacterRangeAttribute, 0, 8000)] {
            guard let v = value(e, name), CFGetTypeID(v) == AXValueGetTypeID() else { continue }
            var range = CFRange()
            guard AXValueGetValue(v as! AXValue, .cfRange, &range), range.location >= 0, range.location <= length else { continue }
            range.location = max(0, range.location - before)
            range.length = min(most, length - range.location)
            var part: CFTypeRef?
            if let r = AXValueCreate(.cfRange, &range),
               AXUIElementCopyParameterizedAttributeValue(e, kAXStringForRangeParameterizedAttribute as CFString, r, &part) == .success { add(part as? String) }
        }
    }

    private func add(_ text: String?) {
        guard let text, !text.isEmpty else { return }
        let lines = text.prefix(8000).split(whereSeparator: \.isNewline).map(String.init)
        count += text.utf8.count
        lock.withLock { found += lines; mute = isBrowser ? !sawPage : count < 200 }
    }

    private func children(_ e: AXUIElement, _ role: String?) -> [AXUIElement] {
        if role == kAXTableRole || role == kAXOutlineRole, let rows = value(e, kAXVisibleRowsAttribute) as? [AXUIElement], !rows.isEmpty { return rows }
        return value(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    // MARK: Waking

    nonisolated(unsafe) private static var woken: Set<pid_t> = []
    private static let guardWoken = NSLock()

    /// Browsers made from Chromium. They show their own buttons at once, but no page.
    private static let browsers = [
        "com.google.Chrome", "org.chromium.Chromium", "company.thebrowser.", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera", "ai.perplexity.comet", "com.openai.atlas",
    ]

    /// Apps made of web pages describe them only when asked, and take some two seconds over it: the next dictation has it.
    /// Electron apps are asked one way, browsers another.
    private static func wake(_ app: AXUIElement, _ pid: pid_t, _ isBrowser: Bool) {
        guard guardWoken.withLock({ woken.insert(pid).inserted }) else { return }
        AXUIElementSetAttributeValue(app, (isBrowser ? "AXEnhancedUserInterface" : "AXManualAccessibility") as CFString, kCFBooleanTrue)
    }

    // MARK: Accessibility

    private func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &out) == .success ? out : nil
    }

    private func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = value(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private func rect(_ p: AnyObject?, _ s: AnyObject?) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              CFGetTypeID(s) == AXValueGetTypeID(), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
