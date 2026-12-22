import Foundation
import Security

/// Looks on GitHub for a newer Kite, when she starts and once a day, and puts it in her place when asked to.
/// It fetches a web address and sends nothing about you or your Mac.
@MainActor final class Update {
    enum Failure: Error { case download, notOurs, notNewer }

    static var releases = URL(string: "https://github.com/devp19/kite-dictation/releases")!    // the tests have their own
    static var wanted: Bool {
        get { UserDefaults.standard.object(forKey: "updates") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "updates") }
    }

    private(set) var version: String?          // the newer one, such as 0.2.0
    var onFound: ((String) -> Void)?
    private let web = URLSession(configuration: .ephemeral), files = FileManager.default

    func watch() async {
        while true {
            if Self.wanted { await look() }
            try? await Task.sleep(for: .seconds(24 * 60 * 60))
        }
    }

    /// GitHub leads "latest" on to the address of the newest version.
    func look() async {
        guard Self.signature != nil else { return }
        var ask = URLRequest(url: Self.releases.appending(path: "latest"))
        ask.httpMethod = "HEAD"
        guard let (_, answer) = try? await web.data(for: ask), (answer as? HTTPURLResponse)?.statusCode == 200,
            let tag = answer.url?.lastPathComponent, tag.hasPrefix("v"), let mine = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        else { return }
        let found = String(tag.dropFirst())
        guard found.compare(mine, options: .numeric) == .orderedDescending, found != version else { return }
        version = found
        onFound?(found)
    }

    /// Fetches the new Kite, makes sure she is ours and newer, and swaps her in. Restart afterwards.
    func install() async throws {
        guard let version, let signature = Self.signature else { throw Failure.download }
        let folder = files.temporaryDirectory.appending(path: "Kite-\(UUID().uuidString)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let (zip, answer) = try await web.download(from: Self.releases.appending(path: "download/v\(version)/Kite.zip"))
        defer { try? files.removeItem(at: zip) }
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.download }
        let unpack = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-x", "-k", zip.path, folder.path])
        unpack.waitUntilExit()

        let app = folder.appending(path: "Kite.app")
        var code: SecStaticCode?
        let whole = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
            SecStaticCodeCheckValidity(code, whole, signature) == errSecSuccess
        else { throw Failure.notOurs }
        guard Home.build(app).compare(Home.build(Bundle.main.bundleURL), options: .numeric) == .orderedDescending else { throw Failure.notNewer }
        _ = try Home.move(app, into: Bundle.main.bundleURL.deletingLastPathComponent())
    }

    /// What macOS and we know Kite by: her name and the certificate of the releases. Nil in a copy you built yourself, which has no updates.
    private static let signature: SecRequirement? = {
        var me: SecCode?, file: SecStaticCode?, known: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &file) == errSecSuccess, let file,
            SecCodeCopyDesignatedRequirement(file, [], &known) == errSecSuccess, let known,
            SecRequirementCopyString(known, [], &text) == errSecSuccess, let text = text as String?
        else { return nil }
        return text.contains("certificate leaf = H\"") ? known : nil
    }()
}
