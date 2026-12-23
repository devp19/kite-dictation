import AppKit
import Carbon
import CoreGraphics

/// The key you hold to talk, or tap twice to talk with your hands free, watched with a listen-only event tap.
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
    /// Tapped twice: it goes on without the key, until onUp after one more tap.
    var onFree: (() -> Void)?

    private var tap: CFMachPort?
    private var held: Key?
    private(set) var isFree = false
    private var since = 0.0, deafUntil = 0.0             // when it went down, and until when it is not listened to
    private var second = false, waiting: Timer?          // whether this press came right after a tap, or may still come
    private static let short = 0.3, between = 0.4        // seconds: a tap, and the time to the next one
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var watchdog: Timer?

    static var key: Key { UserDefaults.standard.string(forKey: "dictateKey").flatMap(Key.init) ?? .rightCommand }

    /// Pressed alone, fn also opens emoji or switches the language, unless Settings, Keyboard says Do Nothing.
    static var fnDoesMore: () -> Bool = {
        let place = "com.apple.HIToolbox" as CFString
        CFPreferencesAppSynchronize(place)
        return CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, place) as? Int != 0
    }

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
                else if flags.rawValue & held.bit == 0 { released() }
            } else if code == Self.key.code {
                let key = Self.key
                let all: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn]
                // With another modifier already down this is a shortcut, not us.
                guard flags.rawValue & key.bit != 0, flags.intersection(all) == key.family, now > deafUntil else { return }
                (held, since) = (key, now)
                // Secure input can swallow the key-up; never leave the microphone open. Otherwise the key-up always comes, and
                // asking macOS instead would cut a hold short: it may call a key up that is still down.
                watchdog = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                    if IsSecureEventInputEnabled() { MainActor.assumeIsolated { self?.releaseIfMissed() } }
                }
                second = waiting != nil
                stopWaiting()
                if !isFree, !second { onDown?() }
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
        released()
    }

    private func released() {
        let tapped = now - since < Self.short
        end()
        if isFree {
            isFree = false
            deafUntil = now + 0.6    // twice to end it, out of habit, must not start another one
            onUp?()
        } else if !tapped {
            onUp?()
        } else if second {
            isFree = true
            onFree?()
        } else {
            waiting = .scheduledTimer(withTimeInterval: Self.between, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.waiting = nil; self?.onUp?() }
            }
        }
    }

    /// Another key came with it, or right after a tap: a shortcut, or typing. With their hands free they may do both.
    private func cancel() {
        guard held != nil || waiting != nil else { return }
        end()
        stopWaiting()
        if !isFree { onCancel?() }
    }

    /// Forgets what is under way, because it ended some other way.
    func drop() {
        isFree = false
        end()
        stopWaiting()
    }

    private func stopWaiting() {
        waiting?.invalidate()
        waiting = nil
    }

    private func end() {
        held = nil
        watchdog?.invalidate()
    }
}
