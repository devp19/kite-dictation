import AppKit
import Carbon
import CoreGraphics

/// The key you hold to talk, watched with a listen-only event tap.
/// Key codes are compared and dropped: nothing typed is ever stored or logged.
@MainActor final class Keys {
    /// The raw value is what UserDefaults holds under "dictateKey".
    enum Key: String, CaseIterable, Sendable {
        case rightOption, rightCommand, rightControl, fn

        var code: CGKeyCode {
            switch self { case .rightOption: 61; case .rightCommand: 54; case .rightControl: 62; case .fn: 63 }
        }
        /// Side-specific bit in CGEventFlags (NX_DEVICER*KEYMASK).
        var bit: UInt64 {
            switch self { case .rightOption: 0x40; case .rightCommand: 0x10; case .rightControl: 0x2000; case .fn: 0x800000 }
        }
        var family: CGEventFlags {
            switch self {
            case .rightOption: .maskAlternate
            case .rightCommand: .maskCommand
            case .rightControl: .maskControl
            case .fn: .maskSecondaryFn
            }
        }
    }

    var onDown: (() -> Void)?
    var onUp: (() -> Void)?
    /// The hold turned out to be a shortcut such as right-Command+C. No onUp follows.
    var onCancel: (() -> Void)?
    var onEscape: (() -> Void)?

    private var tap: CFMachPort?
    private var held: Key?
    private var watchdog: Timer?

    static var key: Key { UserDefaults.standard.string(forKey: "dictateKey").flatMap(Key.init) ?? .rightCommand }

    static var trusted: () -> Bool = { AXIsProcessTrusted() }    // the tests replace it
    /// Accessibility is on and the keys stay hidden all the same. The welcome window puts that right.
    static var refused = false

    /// False until Accessibility is granted, or when macOS keeps the keys from us. Safe to call again.
    @discardableResult func start() -> Bool {
        if tap != nil { return true }
        // Asked before that, macOS notes us down as refused under Input Monitoring, and that beats Accessibility later.
        guard Self.trusted() else { return false }
        let mask: CGEventMask = 1 << CGEventType.flagsChanged.rawValue | 1 << CGEventType.keyDown.rawValue
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
            callback: { _, type, event, me in
                let keys = Unmanaged<Keys>.fromOpaque(me!).takeUnretainedValue()
                let code = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
                let again = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                let ours = event.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid())
                let flags = event.flags
                if !ours { MainActor.assumeIsolated { keys.handle(type, code, flags, again) } }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passRetained(self).toOpaque())  // lives as long as the app
        guard let made = tap, Self.sees(mask) else {
            if let tap { CFMachPortInvalidate(tap) }
            tap = nil
            Unmanaged.passUnretained(self).release()
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, made, 0), .commonModes)
        return true
    }

    /// macOS may hand out a tap that is switched off or misses the letters, without a word.
    private static func sees(_ mask: CGEventMask) -> Bool {
        var count: UInt32 = 0
        CGGetEventTapList(0, nil, &count)
        var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        CGGetEventTapList(count, &taps, &count)
        return taps.prefix(Int(count)).contains { $0.tappingProcess == getpid() && $0.enabled && $0.eventsOfInterest == mask }
    }

    func handle(_ type: CGEventType, _ code: CGKeyCode, _ flags: CGEventFlags, _ again: Bool) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            releaseIfMissed()
        case .flagsChanged:
            if let held {
                if code != held.code { cancel() }
                else if flags.rawValue & held.bit == 0 { end(); onUp?() }
            } else if code == Self.key.code {
                let key = Self.key
                let all: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn]
                // With another modifier already down this is a shortcut, not us.
                guard flags.rawValue & key.bit != 0, flags.intersection(all) == key.family else { return }
                held = key
                // Secure input can swallow the key-up; never leave the microphone open. Otherwise the key-up always comes, and
                // asking macOS instead would cut a hold short: it may call a key up that is still down.
                watchdog = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                    if IsSecureEventInputEnabled() { MainActor.assumeIsolated { self?.releaseIfMissed() } }
                }
                onDown?()
            }
        case .keyDown:
            cancel()
            if code == 53, !again { onEscape?() }
        default: break
        }
    }

    private func releaseIfMissed() {
        // Ask about the modifier, not the key: macOS reports the right-hand keys as up even while they are held.
        guard let held, !CGEventSource.flagsState(.combinedSessionState).contains(held.family) else { return }
        end()
        onUp?()
    }

    private func cancel() {
        guard held != nil else { return }
        end()
        onCancel?()
    }

    private func end() {
        held = nil
        watchdog?.invalidate()
    }
}
