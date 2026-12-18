import Foundation

/// A listening window, like an alarm: "from 10 PM to 6 AM".
struct ListenSchedule: Equatable {
    var start: Date
    var end: Date

    /// Turns times of day into the next real window. A start time already passed today means
    /// "now"; an end time earlier than the start means tomorrow (10 PM → 6 AM).
    static func next(from startTime: Date, to endTime: Date, now: Date = Date(),
                     calendar: Calendar = .current) -> ListenSchedule {
        func today(_ time: Date) -> Date {
            let parts = calendar.dateComponents([.hour, .minute], from: time)
            return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: now)!
        }
        var start = today(startTime)
        var end = today(endTime)
        if end <= start { end = calendar.date(byAdding: .day, value: 1, to: end)! }
        if end <= now {
            start = calendar.date(byAdding: .day, value: 1, to: start)!
            end = calendar.date(byAdding: .day, value: 1, to: end)!
        }
        return ListenSchedule(start: max(start, now), end: end)
    }

    var startsLater: Bool { start > Date().addingTimeInterval(5) }
}

/// What a finished listening session heard, kept so it can be read later.
struct SessionSummary: Codable, Identifiable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        let soundID: String
        var occurrences: Int
        /// Total time the sound was going on, for continuous sounds like snoring or music.
        var seconds: TimeInterval
        var first: Date
        var last: Date
        var id: String { soundID }
        var sound: CatalogSound { SoundCatalog.sound(id: soundID) }

        /// "4 times, first at 11:20 PM, last at 2:05 AM" or "1 h 12 min in total".
        var line: String {
            let amount = seconds >= 60 ? "\(SessionSummary.duration(seconds)) in total"
                       : occurrences == 1 ? "once" : "\(occurrences) times"
            let when = occurrences == 1 && seconds < 60
                ? "at \(first.formatted(date: .omitted, time: .shortened))"
                : "\(first.formatted(date: .omitted, time: .shortened))–\(last.formatted(date: .omitted, time: .shortened))"
            return "\(amount), \(when)"
        }
    }

    struct Counter: Codable, Equatable, Identifiable {
        let soundID: String
        let name: String
        let count: Int
        let target: Int?
        let unit: String
        var id: String { soundID }
        var sound: CatalogSound { SoundCatalog.sound(id: soundID) }
        /// "3 of 3 whistles", "4 rings"
        var line: String { target.map { "\(count) of \($0) \(unit)" } ?? "\(count) \(unit)" }
    }

    var id = UUID()
    let start: Date
    let end: Date
    /// Everything heard, the most heard first.
    let items: [Item]
    let counters: [Counter]
    /// Sounds from the catalog (doorbell, baby, smoke...) with the time each happened.
    let moments: [Moment]
    /// Times listening wasn't working. Nil in summaries saved before gaps were recorded.
    var gaps: [ListeningGap]? = nil
    /// Added later, so optional: summaries saved before them still decode. See SessionInsights.swift.
    var tags: [String]?
    /// Every time a sound was heard, for the sound diary export (capped per session).
    var events: [SessionEvent]?
    /// The loudest sound of the session. Missing in summaries saved before it existed.
    var loudest: Loudest? = nil

    struct Moment: Codable, Equatable, Identifiable {
        var id = UUID()
        let soundID: String
        let at: Date
        let detail: String
        /// The sound clip saved for it, when sound clips are on.
        var clipID: UUID? = nil
        var sound: CatalogSound { SoundCatalog.sound(id: soundID) }
    }

    var length: TimeInterval { end.timeIntervalSince(start) }

    /// "10:02 PM – 6:00 AM, 7 h 58 min"
    var spanLine: String {
        "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened)), "
            + Self.duration(length)
    }

    /// One or two sentences for the notification: "Snoring 1 h 12 min, dog barking 4 times, ..."
    var headline: String { [heardHeadline, gapsHeadline].compactMap { $0 }.joined(separator: " ") }

    private var heardHeadline: String {
        guard !items.isEmpty else { return "Nothing notable was heard." }
        let parts = items.prefix(4).map { item -> String in
            let amount = item.seconds >= 60 ? Self.duration(item.seconds)
                       : item.occurrences == 1 ? "once" : "\(item.occurrences) times"
            return "\(item.sound.name.lowercased()) \(amount)"
        }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst() + (items.count > 4 ? ", and more." : ".")
    }

    /// Plain text for sharing.
    var shareText: String {
        var lines = ["Earshot summary", start.formatted(date: .abbreviated, time: .omitted) + ", " + spanLine, ""]
        lines += items.map { "• \($0.sound.name): \($0.line)" }
        if !counters.isEmpty {
            lines.append("")
            lines += counters.map { "• \($0.name): \($0.line)" }
        }
        if let gaps, !gaps.isEmpty { lines += [""] + gaps.map { "• \($0.line())" } }
        return lines.joined(separator: "\n")
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "\(Int(seconds)) s" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// Builds the summary from the session's timeline and counters.
    static func make(start: Date, end: Date, timeline: [Happening], trackers: [Tracker],
                     gaps: [ListeningGap] = [],
                     clipIDs: [Happening.ID: UUID] = [:]) -> SessionSummary {
        var byID: [String: Item] = [:]
        for h in timeline {
            var item = byID[h.soundID] ?? Item(soundID: h.soundID, occurrences: 0, seconds: 0, first: h.started, last: h.lastHeard)
            item.occurrences += h.occurrences
            item.seconds += h.duration
            item.first = min(item.first, h.started)
            item.last = max(item.last, h.lastHeard)
            byID[h.soundID] = item
        }
        let items = byID.values.sorted {
            ($0.seconds, Double($0.occurrences)) > ($1.seconds, Double($1.occurrences))
        }
        let moments = timeline
            .filter { $0.sound.group != "Other" && $0.soundID != "talking" }
            .sorted { $0.started < $1.started }
            .prefix(30)
            .map { Moment(soundID: $0.soundID, at: $0.started, detail: $0.detail, clipID: clipIDs[$0.id]) }
        let counters = trackers.filter { $0.count > 0 || $0.mode.target != nil }.map {
            Counter(soundID: $0.soundID, name: $0.sound.name, count: $0.count, target: $0.mode.target,
                    unit: $0.sound.units($0.mode.target ?? $0.count))
        }
        return SessionSummary(start: start, end: end, items: items, counters: counters, moments: Array(moments),
                              gaps: gaps,
                              loudest: Loudest.find(in: timeline))
    }
}

/// The last 30 summaries, saved on the phone.
enum SummaryStore {
    private static var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("summaries.json")
    }

    static func load() -> [SessionSummary] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SessionSummary].self, from: data)) ?? []
    }

    static func save(_ summaries: [SessionSummary]) {
        try? JSONEncoder().encode(Array(summaries.prefix(30))).write(to: url)
    }
}
