import AppKit

@main enum Main {
    @MainActor static func main() {
        if Home.settle() { return }
        let app = NSApplication.shared, delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
