import AppKit

@main @MainActor enum Check {
    static var allowed = Set(Permissions.allCases), bad = 0, emoji = true
    static let folder = CommandLine.arguments[1], store = UserDefaults.standard

    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if ProcessInfo.processInfo.environment["REDUCE"] != nil { Motion.reduced = true }
        (Menu.offScreen, Sound.muted) = (true, true)
        Welcome.has = { allowed.contains($0) }
        Keys.fnDoesMore = { emoji }
        Task {
            for dark in [false, true] {
                app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                clean()
                await play(dark ? "dark" : "light")
            }
            clean()
            print(bad == 0 ? "All good" : "\(bad) wrong")
            exit(bad == 0 ? 0 : 1)
        }
        app.run()
    }

    static func clean() { store.removePersistentDomain(forName: ProcessInfo.processInfo.processName); allowed = Set(Permissions.allCases) }
    static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    static func check(_ ok: Bool, _ what: String) { bad += ok ? 0 : 1; print(ok ? "  ok   " : "  WRONG", what) }
    static func all<T: NSView>(_: T.Type, _ view: NSView?) -> [T] { (view?.subviews ?? []).flatMap { [$0 as? T].compactMap { $0 } + all(T.self, $0) } }
    static func button(_ name: String, _ menu: Menu) -> Press? { all(Press.self, menu.window?.contentView).first { $0.accessibilityLabel() == name } }
    static func says(_ words: String, _ menu: Menu) -> Bool { all(NSTextField.self, menu.window?.contentView).contains { $0.stringValue.contains(words) } }

    static func play(_ look: String) async {
        let menu = Menu()
        var updated = 0, helped: [Permissions] = []
        menu.onUpdate = { updated += 1 }
        menu.onHelp = { helped.append($0) }
        menu.open()
        check(says("Starting", menu), "says what she is busy with")
        menu.status = "Getting the model… 43%"
        check(says("43%", menu), "and how far it is, while the panel is open")
        await wait(0.8)
        await save(menu, "\(look)-1-busy")
        menu.status = nil
        check(says("Hold right ⌘", menu), "then how to talk")

        button("globe", menu)?.performClick(nil)
        await wait(0.6)
        var asked = 0
        menu.onKeyboard = { asked += 1 }
        check(says("fn may open emoji", menu), "with fn she says what macOS does with it")
        await save(menu, "\(look)-8-fn")
        emoji = false
        await wait(0.8)
        check(!says("fn may open emoji", menu), "put right in Settings: gone")
        emoji = true
        await wait(0.8)
        button("Open Keyboard settings", menu)?.performClick(nil)
        await wait(0.4)
        check(asked == 1 && menu.window == nil, "Fix leads there")
        menu.open()
        button("right option", menu)?.performClick(nil)
        await wait(0.6)
        check(Keys.key == .rightOption && says("Hold right ⌥", menu), "a key is picked with one press")
        check(all(KeyCap.self, menu.window?.contentView).filter(\.chosen).map(\.key) == [.rightOption], "and only that one is blue")
        let words = button("Show words while I talk", menu)
        check(Menu.words && words?.accessibilityValue() as? Int == 1, "the live words are on")
        words?.performClick(nil)
        await wait(0.8)
        check(!Menu.words && words?.accessibilityValue() as? Int == 0, "and off after a press")
        button("Look for updates", menu)?.performClick(nil)
        await wait(0.8)
        check(!Update.wanted, "so is looking for updates")
        check(button("Copy last dictation", menu) == nil, "nothing to copy yet")
        await save(menu, "\(look)-2-ready")

        button("Edit the names I know", menu)?.performClick(nil)
        await wait(0.4)
        check(says("Names I know", menu) && says("Fix a name", menu), "a page of its own for the names")
        await save(menu, "\(look)-5-no-names")
        for name in ["  Siobhán ", "Joaquín\nMbeki", "Siobhán", "siobhán", "x"] {
            all(NSTextField.self, menu.window?.contentView).first { $0.isEditable }?.stringValue = name
            button("Add", menu)?.performClick(nil)
            await wait(0.4)
        }
        check(Names.own == ["siobhán", "Joaquín Mbeki"], "adds names, each once: \(Names.own)")
        for name in ["Supabase", "Grok Bot", "Wojciech Szczęsny", "Kubernetes", "Tadhg", "Nguyễn", "kubectl", "Saoirse", "Caoimhe"] { Names.add(name) }
        button("Learn when I fix a name", menu)?.performClick(nil)
        await wait(0.4)
        check(!Names.learning, "she can be told not to learn")
        button("Forget Joaquín Mbeki", menu)?.performClick(nil)
        await wait(0.4)
        check(!Names.own.contains("Joaquín Mbeki") && button("Forget Joaquín Mbeki", menu) == nil && button("Forget Tadhg", menu) != nil, "one press takes a name off")
        await save(menu, "\(look)-6-names")
        for i in 0..<60 { Names.add("Name number \(i)") }
        button("Forget Tadhg", menu)?.performClick(nil)
        await wait(0.4)
        check(menu.window!.frame.height < 676 + 60, "many names scroll, \(Int(menu.window!.frame.height)) points")
        await save(menu, "\(look)-7-many")
        button("Done", menu)?.performClick(nil)
        await wait(0.4)
        check(says("Hold right ⌥", menu) && says("Name number 59", menu), "and back")
        menu.close()
        await wait(0.3)
        check(menu.window == nil, "closes")

        menu.last = "Hi Maya, the new office is on the third floor.\nSee you there on Monday at ten."
        menu.update = "9.9.9"
        allowed = [.accessibility]
        menu.open()
        await wait(0.8)
        check(button("Copy last dictation", menu) != nil && button("Allow Microphone", menu) != nil && button("Allow Accessibility", menu) == nil, "shows the last dictation and what is missing")
        await save(menu, "\(look)-3-everything")
        button("Allow Microphone", menu)?.performClick(nil)
        await wait(0.4)
        check(helped == [.microphone], "Allow leads to that permission")
        allowed = Set(Permissions.allCases)
        await wait(0.8)
        check(button("Allow Microphone", menu) == nil, "granted meanwhile: gone")
        let height = menu.window?.contentView?.frame.height ?? 0
        check(height > 0 && height < 760, "fits a small screen, \(Int(height)) points")
        await save(menu, "\(look)-4-update")
        button("Update Kite to 9.9.9", menu)?.performClick(nil)
        await wait(0.4)
        check(updated == 1 && menu.window == nil, "Update starts it and puts the panel away")
        menu.open()
        menu.window?.cancelOperation(nil)
        check(menu.window == nil, "Escape closes it")
    }

    /// screencapture sees only windows that touch a screen; one point is enough. A plain window holds the view meanwhile.
    static func save(_ menu: Menu, _ name: String) async {
        guard let window = menu.window, let view = window.contentView else { return check(false, "picture of \(name)") }
        let holder = NSWindow(contentRect: window.frame, styleMask: .borderless, backing: .buffered, defer: false)
        (holder.isReleasedWhenClosed, holder.isOpaque, holder.backgroundColor, holder.hasShadow) = (false, false, .clear, false)
        window.contentView = NSView()
        holder.contentView = view
        holder.setFrameOrigin(CGPoint(x: (NSScreen.screens.map(\.frame.minX).min() ?? 0) - window.frame.width + 1, y: 40))
        holder.orderFrontRegardless()
        (view as? MenuCard)?.unfold(from: view.frame.width / 2)
        await wait(1)
        let p = Process()
        p.executableURL = URL(filePath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l", "\(holder.windowNumber)", "\(folder)/\(name).png"]
        try? p.run()
        p.waitUntilExit()
        check(p.terminationStatus == 0, "picture of \(name)")
        holder.contentView = NSView()
        window.contentView = view
        holder.orderOut(nil)
        (view as? MenuCard)?.unfold(from: view.frame.width / 2)
    }
}
