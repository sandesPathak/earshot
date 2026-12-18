import Foundation

/// What the home screen and lock screen widgets show, written by the app into the shared
/// App Group container. Every field decodes with a default, so an older or newer app version
/// never leaves the widget blank.
struct WidgetSnapshot: Codable, Equatable {
    static let appGroup = "group.com.san.whistlecounter"
    static let widgetKind = "EarshotStatus"

    /// A sound with a short amount: "Snoring", "1 h 12 min".
    struct Sound: Codable, Equatable {
        var name: String
        var symbol: String
        var tint: UInt32
        var detail: String
    }

    /// The cooker whistle count, drawn as a ring.
    struct Counter: Codable, Equatable {
        var name: String
        var symbol: String
        var tint: UInt32
        var count: Int
        var target: Int?
        var unit: String
    }

    struct Summary: Codable, Equatable {
        /// "Snoring 1 h 12 min, dog barking 4 times."
        var headline: String
        var end: Date
    }

    var isListening = false
    var startedAt: Date?
    /// A scheduled session that hasn't started yet.
    var waitingUntil: Date?
    var endsAt: Date?
    var cooker: Counter?
    var lastSummary: Summary?
    /// While listening: the most heard sounds this session. Otherwise: the last session's.
    var top: [Sound] = []

    init(isListening: Bool = false, startedAt: Date? = nil, waitingUntil: Date? = nil, endsAt: Date? = nil,
         cooker: Counter? = nil, lastSummary: Summary? = nil, top: [Sound] = []) {
        self.isListening = isListening
        self.startedAt = startedAt
        self.waitingUntil = waitingUntil
        self.endsAt = endsAt
        self.cooker = cooker
        self.lastSummary = lastSummary
        self.top = top
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isListening = try container.decodeIfPresent(Bool.self, forKey: .isListening) ?? false
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        waitingUntil = try container.decodeIfPresent(Date.self, forKey: .waitingUntil)
        endsAt = try container.decodeIfPresent(Date.self, forKey: .endsAt)
        cooker = try? container.decodeIfPresent(Counter.self, forKey: .cooker)
        lastSummary = try? container.decodeIfPresent(Summary.self, forKey: .lastSummary)
        top = (try? container.decodeIfPresent([Sound].self, forKey: .top)) ?? []
    }

    /// "Listening, 23 min" for the lock screen.
    func listeningLine(at now: Date) -> String {
        guard isListening, let startedAt else { return "Not listening" }
        let minutes = max(0, Int(now.timeIntervalSince(startedAt) / 60))
        if minutes < 60 { return "Listening, \(minutes) min" }
        return minutes % 60 == 0 ? "Listening, \(minutes / 60) h" : "Listening, \(minutes / 60) h \(minutes % 60) min"
    }

    // MARK: Storage

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget-snapshot.json")
    }

    /// The saved snapshot, or an empty one when the app hasn't written one yet.
    static func load(from url: URL? = fileURL) -> WidgetSnapshot {
        guard let url, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return WidgetSnapshot() }
        return snapshot
    }

    func save(to url: URL? = Self.fileURL) {
        guard let url, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
