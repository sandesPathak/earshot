import Foundation

/// Turns the classifier's stream of confidences (about two a second) into discrete events:
/// one doorbell ring = one event, however many analysis windows it spans.
struct EventGate {
    var onThreshold = 0.6
    var offThreshold = 0.35
    /// The sound must stay below `offThreshold` this long before a new event can start.
    var releaseSeconds = 1.5
    /// Never count two events closer together than this.
    var minIntervalSeconds = 4.0
    /// The sound must keep going this long before it counts; 0 counts it as it starts.
    var minSeconds: TimeInterval = 0

    private var active = false
    private var quietSince: Date?
    private var lastEvent: Date?
    /// Whether the sound going on now has already been counted.
    private var counted = false

    /// Returns true when an event counts: as it starts, or once it has lasted `minSeconds`.
    mutating func feed(_ confidence: Double, at now: Date) -> Bool {
        if active {
            if confidence < offThreshold {
                let since = quietSince ?? now
                quietSince = since
                if now.timeIntervalSince(since) >= releaseSeconds { active = false }
            } else {
                quietSince = nil
            }
            // Only counts while the sound is actually present, not during a short dip.
            guard active, !counted, quietSince == nil, let start = lastEvent,
                  now.timeIntervalSince(start) >= minSeconds else { return false }
            counted = true
            return true
        }
        guard confidence >= onThreshold else { return false }
        if let last = lastEvent, now.timeIntervalSince(last) < minIntervalSeconds { return false }
        active = true
        quietSince = nil
        lastEvent = now
        counted = minSeconds <= 0
        return counted
    }
}

/// Notices sounds nobody is tracking yet and offers to track them.
struct Suggester {
    var confidence = 0.75
    /// Consecutive confident results needed (about one second of sound).
    var streakNeeded = 2
    var snoozeSeconds: TimeInterval = 30 * 60

    private var streaks: [String: Int] = [:]
    private var snoozedUntil: [String: Date] = [:]

    /// Returns a sound to suggest, if one just became clear.
    mutating func feed(_ confidences: [String: Double], tracked: Set<String>, at now: Date) -> CatalogSound? {
        var found: CatalogSound?
        for sound in SoundCatalog.featured where sound.suggestable && !sound.usesWhistleDetector {
            let best = sound.labels.compactMap { confidences[$0] }.max() ?? 0
            streaks[sound.id] = best >= confidence ? (streaks[sound.id] ?? 0) + 1 : 0
            if found == nil, streaks[sound.id]! >= streakNeeded, offerable(sound, tracked: tracked, now: now) {
                found = sound
            }
        }
        if let found { snooze(found.id, now: now) }
        return found
    }

    /// The whistle detector fired but nobody is counting whistles.
    mutating func whistleHeard(tracked: Set<String>, at now: Date) -> CatalogSound? {
        let cooker = SoundCatalog.sound(id: SoundCatalog.cookerWhistleID)
        guard offerable(cooker, tracked: tracked, now: now) else { return nil }
        snooze(cooker.id, now: now)
        return cooker
    }

    mutating func snooze(_ id: String, now: Date) {
        snoozedUntil[id] = now.addingTimeInterval(snoozeSeconds)
    }

    private func offerable(_ sound: CatalogSound, tracked: Set<String>, now: Date) -> Bool {
        !tracked.contains(sound.id) && (snoozedUntil[sound.id] ?? .distantPast) < now
    }
}
