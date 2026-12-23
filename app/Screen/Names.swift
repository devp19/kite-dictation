import Foundation

/// The names they taught her: written into her panel, or picked up when they put one right by hand.
enum Names {
    private static let most = 200

    /// The newest first.
    static var own: [String] {
        get { UserDefaults.standard.stringArray(forKey: "names") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(most)), forKey: "names") }
    }
    /// Whether she picks them up by herself.
    static var learning: Bool {
        get { UserDefaults.standard.object(forKey: "learn") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "learn") }
    }

    /// False when there was nothing to add. Another spelling takes the place of the old one.
    @discardableResult static func add(_ text: String) -> Bool {
        let name = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (2...60).contains(name.count), name.contains(where: \.isLetter), !own.contains(name) else { return false }
        own = [name] + own.filter { $0.lowercased() != name.lowercased() }
        return true
    }
    static func remove(_ name: String) { own.removeAll { $0 == name } }
}
