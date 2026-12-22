import AppKit

/// Opened from the disk image or from Downloads, she moves into Applications by herself. macOS asks for permissions
/// per place, and a copy that runs from a disk image is gone after a restart.
@MainActor enum Home {
    /// True when the copy in Applications has been started and this one should quit.
    static func settle(in folder: URL = URL(filePath: "/Applications")) -> Bool {
        let app = Bundle.main.bundleURL
        guard strays(app), let home = try? move(app, into: folder) else { return false }
        let open = try? Process.run(URL(filePath: "/usr/bin/open"), arguments: ["-n", home.path])
        open?.waitUntilExit()
        return open?.terminationStatus == 0
    }

    /// macOS runs a fresh download from a hidden read-only place, so that counts like a disk image.
    private static func strays(_ app: URL) -> Bool {
        let readOnly = try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly
        return readOnly == true || app.path.contains("/AppTranslocation/") || app.path.hasPrefix(URL.downloadsDirectory.path + "/")
    }

    /// Copies her into the folder and returns the copy, or a newer one that is already there. Another app of that name stays.
    static func move(_ app: URL, into folder: URL) throws -> URL {
        let files = FileManager.default, home = folder.appending(path: "Kite.app")
        let there = Bundle.info(home), mine = Bundle.info(app)
        if files.fileExists(atPath: home.path) {
            guard there.id == mine.id else { throw CocoaError(.fileWriteFileExists) }
            if there.build.compare(mine.build, options: .numeric) == .orderedDescending { return home }
        }
        let copy = folder.appending(path: ".Kite-\(UUID().uuidString).app")
        do {
            try files.copyItem(at: app, to: copy)
            // She only runs because they allowed her. Without this macOS would stop the copy and ask again.
            for path in [""] + (files.subpaths(atPath: copy.path) ?? []) {
                removexattr(copy.appending(path: path).path, "com.apple.quarantine", XATTR_NOFOLLOW)
            }
            if files.fileExists(atPath: home.path) {
                for old in NSRunningApplication.runningApplications(withBundleIdentifier: mine.id) where old.bundleURL?.path == home.path && old != .current { old.terminate() }
                _ = try files.replaceItemAt(home, withItemAt: copy)
            } else {
                try files.moveItem(at: copy, to: home)
            }
        } catch {
            try? files.removeItem(at: copy)
            throw error
        }
        return home
    }
}

extension Home {
    static func build(_ app: URL) -> String { Bundle.info(app).build }
}

private extension Bundle {
    /// Read from the file, because `Bundle` remembers what was there before.
    static func info(_ app: URL) -> (id: String, build: String) {
        let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        return (info?["CFBundleIdentifier"] as? String ?? "", info?["CFBundleVersion"] as? String ?? "")
    }
}
