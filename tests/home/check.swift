import AppKit

/// A stand-in for Kite without a window: it settles in like her and writes down where it runs.
@main enum Check {
    @MainActor static func main() throws {
        let here = Bundle.main.bundleURL, info = Bundle.main.infoDictionary!
        let folder = URL(filePath: info["Folder"] as! String), log = URL(filePath: info["Log"] as! String)
        if Home.settle(in: folder) { return }
        let old = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        try (old + here.resolvingSymlinksInPath().path + "\n").write(to: log, atomically: true, encoding: .utf8)
    }
}
