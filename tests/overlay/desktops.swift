import AppKit

/// Takes Kite's window off the desktop in front, as macOS sometimes does, and looks whether she still comes up there.
/// The window is empty and see-through. SkyLight is private: only this test uses it, and only on its own window.
@main @MainActor struct DesktopsCheck {
    typealias Connection = @convention(c) () -> Int32
    typealias Spaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    typealias Active = @convention(c) (Int32) -> UInt64
    typealias Remove = @convention(c) (Int32, CFArray, CFArray) -> Void

    static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        func find<T>(_ name: String, _: T.Type) -> T { unsafeBitCast(dlsym(lib, name)!, to: T.self) }
        let me = find("SLSMainConnectionID", Connection.self)()
        let panel = Panel(), here = Int(find("SLSGetActiveSpace", Active.self)(me))
        func desktops() -> [Int] { find("SLSCopySpacesForWindows", Spaces.self)(me, 7, [panel.windowNumber] as CFArray)?.takeRetainedValue() as? [Int] ?? [] }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        var failed = false
        func expect(_ what: String, _ ok: Bool) { print(ok ? "  ok   " : "  FAIL ", what); failed = failed || !ok }

        panel.alphaValue = 0
        panel.place(CGRect(x: 0, y: 0, width: 64, height: 64))
        panel.show()
        expect("a new window needs no mending", !panel.mending)
        wait(0.2)
        let all = desktops()
        expect("she is on all \(all.count) desktops", all.contains(here))
        for round in 1...3 {
            panel.orderOut(nil)
            wait(0.1)
            find("SLSRemoveWindowsFromSpaces", Remove.self)(me, [panel.windowNumber] as CFArray, all as CFArray)
            wait(0.1)
            if panel.isOnActiveSpace { print("could not take her off the desktop"); exit(2) }
            panel.show()
            wait(0.2)
            expect("taken off \(round)×, she comes up here again", panel.isOnActiveSpace && panel.isVisible)
            expect("and on every desktop", Set(desktops()) == Set(all))
        }
        panel.orderOut(nil)
        wait(0.1)
        find("SLSRemoveWindowsFromSpaces", Remove.self)(me, [panel.windowNumber] as CFArray, all as CFArray)
        panel.show()
        panel.orderOut(nil)
        wait(0.2)
        expect("let go at once, she stays away", !panel.isVisible)
        exit(failed ? 1 : 0)
    }
}
