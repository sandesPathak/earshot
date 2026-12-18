import Foundation

/// Things that might explain a bad night, like SnoreLab's factors: "alcohol", "window open".
enum SessionTags {
    static let presets = ["Late meal", "Alcohol", "Cold", "Window open", "Guests"]

    private static let customKey = "customSessionTags"

    /// Tags the user typed before, offered again next time.
    static var custom: [String] {
        get { UserDefaults.standard.stringArray(forKey: customKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: customKey) }
    }

    /// Presets first, then the user's own, without duplicates (ignoring case).
    static var all: [String] { merged(presets, custom) }

    static func merged(_ first: [String], _ second: [String]) -> [String] {
        var seen = Set<String>()
        return (first + second).filter { seen.insert($0.lowercased()).inserted }
    }

    /// Trims a typed tag; returns nil when nothing is left.
    static func clean(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(30))
    }

    /// Remembers a new custom tag so it's offered on later sessions.
    static func remember(_ tag: String) {
        guard !all.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) else { return }
        custom.append(tag)
    }
}

extension SessionSummary {
    /// The session's tags; empty for sessions saved before tags existed.
    var tagList: [String] { tags ?? [] }

    func hasTag(_ tag: String) -> Bool {
        tagList.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }
}
