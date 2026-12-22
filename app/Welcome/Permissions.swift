import AVFoundation
import AppKit
import ApplicationServices

/// The three things macOS must allow. Checking never prompts; only `request` does.
enum Permissions: String, CaseIterable, Sendable {
    case microphone = "Microphone", accessibility = "Accessibility", screen = "ScreenCapture"

    var granted: Bool {
        switch self {
        case .microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .screen: CGPreflightScreenCaptureAccess()  // a fresh grant needs a restart, see `seesTitles`
        case .accessibility: AXIsProcessTrusted()
        }
    }

    /// Shows the system prompt the first time. macOS never asks twice, so afterwards open Settings.
    @MainActor func request() async {
        switch self {
        case .microphone where AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined:
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        case .screen where CGRequestScreenCaptureAccess(): break
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        default: if !granted { openSettings() }
        }
    }

    @MainActor func openSettings() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_\(rawValue)"
        NSWorkspace.shared.open(URL(string: pane)!)
    }

    // MARK: What the list in Settings looks like

    nonisolated(unsafe) static var system = ProcessInfo.processInfo.operatingSystemVersion  // the demo pretends

    private static func since(_ major: Int, _ minor: Int) -> Bool {
        (system.majorVersion, system.minorVersion) >= (major, minor)
    }

    /// The list's name in System Settings. Apple renamed Accessibility twice within macOS 27.
    var pane: String {
        switch self {
        case .microphone: "Microphone"
        case .screen: "Screen & System Audio Recording"
        case .accessibility:
            Self.since(27, 3) ? "System & App Protection Override" : Self.since(27, 0) ? "Device Control and Data Access" : "Accessibility"
        }
    }

    /// Until macOS 27.2 an app can be dropped into the list. The microphone's list never took any.
    var takesDrops: Bool { self != .microphone && !Self.since(27, 3) }
    /// From macOS 27.3 this one is added with + and confirmed point by point.
    var isOverride: Bool { self == .accessibility && Self.since(27, 3) }

    /// macOS tells a running app about Screen Recording only after a restart, but shows it the titles of other apps' windows at once.
    static var seesTitles: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains {
            $0[kCGWindowLayer as String] as? Int == 0 && $0[kCGWindowOwnerPID as String] as? pid_t != getpid()
                && ($0[kCGWindowName as String] as? String)?.isEmpty == false
        }
    }
}
