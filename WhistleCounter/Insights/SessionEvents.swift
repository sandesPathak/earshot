import Foundation

/// One stretch of time a sound was heard: a single bark, or ten minutes of snoring.
/// Saved with each session so the sound diary can list exact times.
struct SessionEvent: Codable, Equatable {
    let soundID: String
    let start: Date
    var end: Date

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
    var sound: CatalogSound { SoundCatalog.sound(id: soundID) }

    // Short keys: a session can hold a thousand of these, and 30 sessions are kept.
    private enum CodingKeys: String, CodingKey {
        case soundID = "id", start = "s", end = "e"
    }
}

/// Builds a session's event list from the recognizer's results as they arrive.
/// A sound heard again within `continueWithin` seconds extends the same event,
/// the same rule the timeline uses to tell one bark from the next.
struct EventDiary {
    static let maxEvents = 1000

    var continueWithin: TimeInterval = 6
    private(set) var events: [SessionEvent] = []
    /// Index of each sound's latest event, so extending one is O(1).
    private var latest: [String: Int] = [:]

    init() {}

    /// Carries on from a session's saved events, after Earshot was closed.
    init(restoring saved: [SessionEvent]) {
        events = Array(saved.prefix(Self.maxEvents))
        for (index, event) in events.enumerated() { latest[event.soundID] = index }
    }

    /// Records the sounds heard in one result.
    mutating func note(_ soundIDs: [String], at time: Date) {
        for soundID in soundIDs { note(soundID, at: time) }
    }

    mutating func note(_ soundID: String, at time: Date) {
        if let index = latest[soundID], time.timeIntervalSince(events[index].end) <= continueWithin {
            events[index].end = max(events[index].end, time)
            return
        }
        // Past the cap the earliest events are kept: a diary needs its start more than its end.
        guard events.count < Self.maxEvents else { return }
        events.append(SessionEvent(soundID: soundID, start: time, end: time))
        latest[soundID] = events.count - 1
    }

    /// The finished list, leaving out sounds the user marked as wrong during the session.
    func events(excluding muted: Set<String>) -> [SessionEvent] {
        events.filter { !muted.contains($0.soundID) }
    }
}
