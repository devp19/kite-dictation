import Foundation

/// A stand-in for Kite without a window: looks for an update, installs it, and says how it went.
@main enum Check {
    @MainActor static func main() async {
        Update.releases = URL(string: Bundle.main.infoDictionary!["Releases"] as! String)!
        let update = Update()
        await update.look()
        guard update.version != nil else { return print("nothing new") }
        do { try await update.install(); print("installed") } catch { print(error) }
    }
}
