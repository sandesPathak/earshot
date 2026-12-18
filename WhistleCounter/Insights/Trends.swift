import Foundation

/// How a sound is measured across sessions: snoring in minutes, barks as a count.
enum TrendMetric: Equatable {
    case minutes
    case count

    /// "42 min", "1 h 5 min", "6 times", "2.5 times".
    func format(_ value: Double) -> String {
        switch self {
        case .minutes:
            return value >= 60 ? SessionSummary.duration(value * 60) : "\(Int(value.rounded())) min"
        case .count:
            let rounded = (value * 10).rounded() / 10
            let number = rounded == rounded.rounded() ? "\(Int(rounded))" : String(format: "%.1f", rounded)
            return rounded == 1 ? "once" : "\(number) times"
        }
    }

    /// Axis title, e.g. "Minutes" or "Times".
    var axisTitle: String { self == .minutes ? "Minutes" : "Times" }
}

/// One session's value for one sound, a bar in the chart.
struct TrendPoint: Identifiable, Equatable {
    let sessionID: UUID
    let date: Date
    let value: Double
    var id: UUID { sessionID }
}

struct SoundTrend: Equatable {
    let soundID: String
    let metric: TrendMetric
    /// Oldest first, one per session, zero when the sound wasn't heard.
    let points: [TrendPoint]
}

/// "Snoring averaged 42 min on nights tagged alcohol vs 18 min otherwise."
struct TagComparison: Equatable {
    let tag: String
    let metric: TrendMetric
    let taggedAverage: Double
    let otherAverage: Double
    let taggedSessions: Int
    let otherSessions: Int
    /// "nights" when most sessions were overnight, otherwise "sessions".
    let sessionWord: String

    func sentence(soundName: String) -> String {
        "\(soundName) averaged \(metric.format(taggedAverage)) on \(sessionWord) tagged \(tag.lowercased()) "
            + "vs \(metric.format(otherAverage)) otherwise."
    }
}

/// Turns saved summaries (newest first, as the engine keeps them) into trends.
enum Trends {
    static let sessionLimit = 14
    /// An average stretch this long or longer means the sound is measured in minutes.
    static let continuousSeconds: TimeInterval = 20

    /// The sounds worth charting: heard in the most sessions, then heard the most times.
    static func topSounds(in summaries: [SessionSummary], limit: Int = 5) -> [String] {
        var sessionsWith: [String: Int] = [:]
        var occurrences: [String: Int] = [:]
        for summary in summaries.prefix(sessionLimit) {
            for item in summary.items {
                sessionsWith[item.soundID, default: 0] += 1
                occurrences[item.soundID, default: 0] += item.occurrences
            }
        }
        return sessionsWith.keys.sorted {
            (sessionsWith[$0]!, occurrences[$0]!, $1) > (sessionsWith[$1]!, occurrences[$1]!, $0)
        }
        .prefix(limit).map { $0 }
    }

    /// Minutes for sounds that go on (snoring, music), a count for sounds that come and go (barks).
    static func metric(for soundID: String, in summaries: [SessionSummary]) -> TrendMetric {
        let items = summaries.compactMap { $0.items.first { $0.soundID == soundID } }
        let seconds = items.reduce(0) { $0 + $1.seconds }
        let times = items.reduce(0) { $0 + $1.occurrences }
        guard times > 0 else { return .count }
        return seconds / Double(times) >= continuousSeconds ? .minutes : .count
    }

    static func value(of soundID: String, in summary: SessionSummary, metric: TrendMetric) -> Double {
        guard let item = summary.items.first(where: { $0.soundID == soundID }) else { return 0 }
        return metric == .minutes ? item.seconds / 60 : Double(item.occurrences)
    }

    /// The last 14 sessions for one sound, oldest first.
    static func trend(for soundID: String, in summaries: [SessionSummary]) -> SoundTrend {
        let recent = Array(summaries.prefix(sessionLimit))
        let metric = metric(for: soundID, in: recent)
        let points = recent.reversed().map {
            TrendPoint(sessionID: $0.id, date: $0.start, value: value(of: soundID, in: $0, metric: metric))
        }
        return SoundTrend(soundID: soundID, metric: metric, points: points)
    }

    /// Every tag used on at least one session, most used first.
    static func tagsInUse(_ summaries: [SessionSummary]) -> [String] {
        var counts: [String: Int] = [:]
        var display: [String: String] = [:]
        for tag in summaries.flatMap(\.tagList) {
            counts[tag.lowercased(), default: 0] += 1
            display[tag.lowercased()] = display[tag.lowercased()] ?? tag
        }
        return counts.keys.sorted { (counts[$0]!, $1) > (counts[$1]!, $0) }.map { display[$0]! }
    }

    /// Fewer sessions than this on either side and a comparison says more about chance than the tag.
    static let minSessionsPerSide = 2

    /// Compares sessions with a tag to the rest. Nil unless both sides have enough sessions.
    /// Sessions where the sound wasn't heard count as zero, so a quiet night lowers the average.
    static func comparison(soundID: String, tag: String, in summaries: [SessionSummary]) -> TagComparison? {
        let tagged = summaries.filter { $0.hasTag(tag) }
        let others = summaries.filter { !$0.hasTag(tag) }
        guard tagged.count >= minSessionsPerSide, others.count >= minSessionsPerSide else { return nil }
        let metric = metric(for: soundID, in: summaries)
        func average(_ group: [SessionSummary]) -> Double {
            group.reduce(0) { $0 + value(of: soundID, in: $1, metric: metric) } / Double(group.count)
        }
        let overnight = summaries.filter { !Calendar.current.isDate($0.start, inSameDayAs: $0.end) }.count
        return TagComparison(tag: tag, metric: metric, taggedAverage: average(tagged), otherAverage: average(others),
                             taggedSessions: tagged.count, otherSessions: others.count,
                             sessionWord: overnight * 2 > summaries.count ? "nights" : "sessions")
    }

    /// A comparison for each tag in use, the biggest difference first.
    static func comparisons(soundID: String, in summaries: [SessionSummary]) -> [TagComparison] {
        tagsInUse(summaries)
            .compactMap { comparison(soundID: soundID, tag: $0, in: summaries) }
            .sorted { abs($0.taggedAverage - $0.otherAverage) > abs($1.taggedAverage - $1.otherAverage) }
    }
}
