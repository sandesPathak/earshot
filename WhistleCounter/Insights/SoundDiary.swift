import Foundation

/// One line of the sound diary: when a sound started and stopped.
struct DiaryEntry: Equatable {
    let soundID: String
    let start: Date
    /// Nil for sessions saved before full event lists existed; they only kept start times.
    let end: Date?

    var duration: TimeInterval? { end.map { max(0, $0.timeIntervalSince(start)) } }
    var sound: CatalogSound { SoundCatalog.sound(id: soundID) }
}

/// A log of one sound across saved sessions, e.g. a neighbour's dog for a council complaint.
enum SoundDiary {
    /// Sounds that appear in any saved session, most sessions first.
    static func sounds(in summaries: [SessionSummary]) -> [String] {
        var sessions: [String: Int] = [:]
        for summary in summaries {
            let ids = Set(summary.items.map(\.soundID) + (summary.events ?? []).map(\.soundID))
            for id in ids { sessions[id, default: 0] += 1 }
        }
        return sessions.keys.sorted { (sessions[$0]!, $1) > (sessions[$1]!, $0) }
    }

    /// Every time `soundID` was heard from the start of `from`'s day to the end of `to`'s day,
    /// oldest first.
    static func entries(for soundID: String, from: Date, to: Date, in summaries: [SessionSummary],
                        calendar: Calendar = .current) -> [DiaryEntry] {
        let lower = calendar.startOfDay(for: min(from, to))
        let upper = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(from, to)))!
        return summaries
            .flatMap { entries(for: soundID, in: $0) }
            .filter { $0.start >= lower && $0.start < upper }
            .sorted { $0.start < $1.start }
    }

    /// A session's entries for one sound. Older sessions fall back to their moments (start times only).
    private static func entries(for soundID: String, in summary: SessionSummary) -> [DiaryEntry] {
        if let events = summary.events {
            return events.filter { $0.soundID == soundID }
                .map { DiaryEntry(soundID: $0.soundID, start: $0.start, end: $0.end) }
        }
        return summary.moments.filter { $0.soundID == soundID }
            .map { DiaryEntry(soundID: $0.soundID, start: $0.at, end: nil) }
    }

    static let csvHeader = "date,start_time,end_time,duration_seconds,sound"

    /// One row per entry; end time and duration are blank where they weren't kept.
    static func csv(_ entries: [DiaryEntry], timeZone: TimeZone = .current) -> String {
        let date = formatter("yyyy-MM-dd", timeZone)
        let time = formatter("HH:mm:ss", timeZone)
        let rows = entries.map { entry -> String in
            [date.string(from: entry.start),
             time.string(from: entry.start),
             entry.end.map(time.string) ?? "",
             entry.duration.map { "\(Int($0.rounded()))" } ?? "",
             csvField(entry.sound.name)].joined(separator: ",")
        }
        return ([csvHeader] + rows).joined(separator: "\n") + "\n"
    }

    /// Quotes a field only when it needs it, doubling any quotes inside (RFC 4180).
    static func csvField(_ text: String) -> String {
        guard text.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Fixed-format so the file reads the same on every phone, whatever its region settings.
    static func formatter(_ format: String, _ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }

    /// "earshot-dog-barking-2026-12-01-to-2026-12-18"
    static func fileStem(soundID: String, from: Date, to: Date, timeZone: TimeZone = .current) -> String {
        let date = formatter("yyyy-MM-dd", timeZone)
        let name = SoundCatalog.sound(id: soundID).name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            .joined(separator: "-")
        return "earshot-\(name)-\(date.string(from: min(from, to)))-to-\(date.string(from: max(from, to)))"
    }
}
