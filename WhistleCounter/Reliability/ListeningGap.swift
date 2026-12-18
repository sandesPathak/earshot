import Foundation

/// A stretch of a session when Earshot wasn't able to listen, kept with the summary so
/// "nothing was heard" is never mistaken for "nothing happened".
struct ListeningGap: Codable, Equatable, Identifiable {
    enum Reason: String, Codable {
        case interruption, recognizerRestart, micRestart, noAudio, appClosed

        /// Ends the sentence "Not listening 2:13–2:14 AM, …".
        var phrase: String {
            switch self {
            case .appClosed: "Earshot was closed"
            case .interruption: "a phone call or Siri"
            case .recognizerRestart: "the sound recognizer restarted"
            case .micRestart: "the microphone restarted"
            case .noAudio: "no sound from the microphone"
            }
        }

        /// When gaps merge, the reason a person can act on wins over the technical ones.
        var priority: Int {
            switch self {
            case .appClosed: 4
            case .interruption: 3
            case .noAudio: 2
            case .micRestart: 1
            case .recognizerRestart: 0
            }
        }
    }

    var id = UUID()
    var start: Date
    var end: Date
    var reason: Reason

    var duration: TimeInterval { end.timeIntervalSince(start) }

    /// "Not listening 2:13–2:14 AM, a phone call or Siri", or within one minute,
    /// "Not listening at 2:13 AM for 40 s, the microphone restarted".
    func line(locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = locale
        style.timeZone = timeZone
        let from = start.formatted(style)
        let to = end.formatted(style)
        if from == to {
            return "Not listening at \(from) for \(SessionSummary.duration(duration)), \(reason.phrase)"
        }
        return "Not listening \(Self.range(from, to)), \(reason.phrase)"
    }

    /// "2:13 AM" and "2:14 AM" become "2:13–2:14 AM"; 24-hour times are left whole.
    static func range(_ from: String, _ to: String) -> String {
        let fromSuffix = from.drop { !$0.isLetter }
        let toSuffix = to.drop { !$0.isLetter }
        guard !fromSuffix.isEmpty, fromSuffix == toSuffix, from.hasSuffix(fromSuffix) else { return "\(from)–\(to)" }
        let trimmed = from.dropLast(fromSuffix.count).trimmingCharacters(in: .whitespaces)
        return "\(trimmed)–\(to)"
    }
}

/// Collects the gaps in one session. A gap opens when something goes wrong and closes
/// when the recognizer produces a result again, so every gap ends with listening proven
/// to work. Nearby gaps merge and blips too short to matter are dropped.
struct GapRecorder {
    /// Shorter gaps are dropped: the recognizer needs about 3 s of sound after any restart,
    /// so a few seconds is normal recovery, not missed listening.
    var minimumSeconds: TimeInterval = 5
    /// A gap starting this soon after the last one ends extends it instead.
    var mergeWithinSeconds: TimeInterval = 30
    /// Keeps a summary small even on a bad night.
    var maximumGaps = 50

    private(set) var gaps: [ListeningGap] = []
    private var open: (start: Date, reason: Reason)?

    typealias Reason = ListeningGap.Reason

    var isOpen: Bool { open != nil }

    /// Opens a gap starting at `since` (when listening last worked). If one is already open,
    /// it keeps its start and takes the more meaningful reason.
    mutating func begin(_ reason: Reason, since start: Date) {
        if let current = open {
            if reason.priority > current.reason.priority { open = (current.start, reason) }
            return
        }
        open = (start, reason)
    }

    /// Listening works again.
    mutating func close(at end: Date) {
        guard let current = open else { return }
        open = nil
        add(ListeningGap(start: current.start, end: max(end, current.start), reason: current.reason))
    }

    /// Closes any open gap at the session's end and returns them all, oldest first.
    mutating func finish(at end: Date) -> [ListeningGap] {
        close(at: end)
        return gaps
    }

    mutating func reset() {
        gaps = []
        open = nil
    }

    private mutating func add(_ gap: ListeningGap) {
        if var last = gaps.last, gap.start.timeIntervalSince(last.end) < mergeWithinSeconds {
            last.end = max(last.end, gap.end)
            if gap.reason.priority > last.reason.priority { last.reason = gap.reason }
            gaps[gaps.count - 1] = last
            return
        }
        guard gap.duration >= minimumSeconds, gaps.count < maximumGaps else { return }
        gaps.append(gap)
    }
}

extension SessionSummary {
    /// Time spent not listening, 0 for summaries saved before gaps were recorded.
    var gapSeconds: TimeInterval { (gaps ?? []).reduce(0) { $0 + $1.duration } }

    /// Added to the headline only when it matters: more than a minute in total.
    var gapsHeadline: String? {
        guard gapSeconds > 60 else { return nil }
        return "Earshot wasn't listening for \(Self.duration(gapSeconds))."
    }
}

#if DEBUG
extension ListeningGap {
    /// Two made-up gaps for `-demo gaps` screenshots: a phone call and a stuck microphone.
    static func demo(end: Date) -> [ListeningGap] {
        let call = end.addingTimeInterval(-4 * 3600)
        let stuck = end.addingTimeInterval(-2 * 3600)
        return [ListeningGap(start: call, end: call.addingTimeInterval(95), reason: .interruption),
                ListeningGap(start: stuck, end: stuck.addingTimeInterval(40), reason: .noAudio)]
    }
}
#endif
