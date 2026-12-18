import Foundation

/// The session in progress, saved as it runs, so closing Earshot (or iOS closing it) loses
/// nothing: on the next open it offers to carry on or to end it with a summary.
/// Tracker counts are saved separately, with the trackers.
struct SessionDraft: Codable, Equatable {
    var startedAt: Date
    /// When this copy was saved: about when listening stopped, if Earshot was closed.
    var savedAt: Date
    var scheduleStart: Date?
    var scheduleEnd: Date?
    var timeline: [Happening]
    var events: [SessionEvent]
    var gaps: [ListeningGap] = []
    var cookerTimerStart: Date?
    var cookerTimerEnd: Date?

    /// The listening window, if the session was scheduled.
    var schedule: ListenSchedule? {
        guard let scheduleStart, let scheduleEnd else { return nil }
        return ListenSchedule(start: scheduleStart, end: scheduleEnd)
    }

    /// A scheduled session whose end has passed can't carry on; it can only be summed up.
    func canCarryOn(now: Date = Date()) -> Bool {
        guard let scheduleEnd else { return true }
        return scheduleEnd > now
    }

    /// The time Earshot was closed, as a gap for the summary.
    func closedGap(until now: Date = Date()) -> ListeningGap? {
        guard now.timeIntervalSince(savedAt) >= GapRecorder().minimumSeconds else { return nil }
        return ListeningGap(start: savedAt, end: now, reason: .appClosed)
    }

    /// "Listening stopped at 7:42 PM when Earshot closed."
    var stoppedLine: String {
        "Listening stopped at \(savedAt.formatted(date: .omitted, time: .shortened)) when Earshot closed."
    }
}

/// Keeps one draft in Documents/session-draft.json.
enum SessionDraftStore {
    static var url: URL {
        URL.documentsDirectory.appending(path: "session-draft.json")
    }

    static func load(from url: URL = url) -> SessionDraft? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SessionDraft.self, from: data)
    }

    static func save(_ draft: SessionDraft, to url: URL = url) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear(at url: URL = url) {
        try? FileManager.default.removeItem(at: url)
    }
}
