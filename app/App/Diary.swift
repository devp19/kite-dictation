import Foundation

/// What she heard, saw and did, in ~/Library/Logs/Kite.log, to find out why something went wrong.
/// Off unless asked for: defaults write io.github.devp19.kite log -bool true. It never leaves the Mac.
enum Diary {
    static let file = URL.libraryDirectory.appending(path: "Logs/Kite.log")
    private static let on = UserDefaults.standard.bool(forKey: "log")
    private static let queue = DispatchQueue(label: "diary", qos: .utility)

    static func note(_ kind: String, _ text: @autoclosure () -> String) {
        guard on else { return }
        let line = "\(Date.now.formatted(.iso8601.time(includingFractionalSeconds: true)))  \(kind)  \(text().replacing("\n", with: " / ").prefix(600))\n"
        queue.async {
            if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 500_000 { try? FileManager.default.removeItem(at: file) }
            if let h = try? FileHandle(forWritingTo: file) { defer { try? h.close() }; _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)) }
            else { FileManager.default.createFile(atPath: file.path, contents: Data(line.utf8), attributes: [.posixPermissions: 0o600]) }
        }
    }
}
