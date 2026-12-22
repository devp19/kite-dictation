import Foundation

/// The Rust backend, delivered on the main actor.
@MainActor final class Backend {
    enum Event: Sendable { case progress(Double), ready, done(String, ms: Double), error(String) }

    var onEvent: ((UInt64, Event) -> Void)?
    private var raw: OpaquePointer?

    init(models: URL) {
        // The backend lives as long as the app, so an unretained reference is safe.
        raw = kite_new(models.path, received, Unmanaged.passUnretained(self).toOpaque())
    }

    /// Must run before the process exits: the GPU driver aborts if the model is still loaded.
    func close() {
        kite_free(raw)
        raw = nil
    }

    func warm() { kite_warm(raw) }
    func cancel() { kite_cancel(raw) }
    /// What was said so far, so that long dictations are nearly done when the key goes up.
    func hear(_ spoken: String, terms: [String], unsure: [String]) {
        kite_hear(raw, spoken, terms.joined(separator: "\n"), unsure.joined(separator: "\n"))
    }
    /// `terms` are names on their screen, to be spelled as they are there; `unsure` are words that were hard to hear.
    func write(_ spoken: String, selected: String, terms: [String], unsure: [String]) -> UInt64 {
        kite_write(raw, spoken, selected, terms.joined(separator: "\n"), unsure.joined(separator: "\n"))
    }
}

/// Runs on the backend's own threads, so it must not be isolated to the main actor.
private let received: KiteCallback = { me, turn, kind, text, count, value in
    let string = text.map { String(decoding: UnsafeRawBufferPointer(start: $0, count: count), as: UTF8.self) } ?? ""
    let event: Backend.Event = switch Int(kind) {
    case KITE_PROGRESS: .progress(value)
    case KITE_READY: .ready
    case KITE_DONE: .done(string, ms: value)
    default: .error(string)
    }
    let backend = Unmanaged<Backend>.fromOpaque(me!).takeUnretainedValue()
    DispatchQueue.main.async { backend.onEvent?(turn, event) }
}
