import Foundation

/// One thing that happened around you: a sound heard once, a few times, or for a while.
struct Happening: Identifiable, Equatable, Codable {
    var id = UUID()
    let soundID: String
    let started: Date
    var lastHeard: Date
    /// Separate times it was heard (a dog barking three times in a minute is one row, ×3).
    var occurrences = 1
    var source: SoundSource = .unknown
    /// Time the sound was actually going on: gaps between separate barks don't count.
    var heardFor: TimeInterval = 0
    /// When each separate occurrence started (the first 30).
    var times: [Date] = []
    /// The recognizer's labels behind this row, with the highest confidence each reached.
    var labels: [String: Double] = [:]
    /// The loudest level (dBFS) while it was heard, and when. See `Loudness`.
    var loudestDb: Float?
    var loudestAt: Date?

    var sound: CatalogSound { SoundCatalog.sound(id: soundID) }
    var duration: TimeInterval { heardFor }
    var peak: Double { labels.values.max() ?? 0 }

    /// "3 times", "for 4 min", "from a phone or small speaker", or "".
    var detail: String {
        var parts: [String] = []
        if occurrences > 1 { parts.append("\(occurrences) times") }
        if duration >= 60 { parts.append("for \(Int(duration / 60)) min") }
        if source == .smallSpeaker { parts.append("from a phone speaker") }
        return parts.joined(separator: ", ")
    }

    /// "Engine idling 82%, engine 64%": what the recognizer heard, surest first.
    var labelLine: String {
        labels.sorted { $0.value > $1.value }.prefix(2)
            .map { "\(SoundCatalog.labelName($0.key)) \(Int($0.value * 100))%" }
            .joined(separator: ", ")
    }
}

/// A sound being heard at this moment.
struct NowSound: Identifiable, Equatable {
    let sound: CatalogSound
    let confidence: Double
    var source: SoundSource = .unknown
    var since: Date
    /// The recognizer's label behind it, e.g. "engine_idling".
    var label = ""
    var id: String { sound.id }

    /// "From a phone or small speaker" / "Live, or a big speaker", for music and voices.
    var sourceLine: String? {
        switch source {
        case .smallSpeaker: "From a phone or small speaker"
        case .liveOrFullRange: "Live, or a big speaker"
        case .unknown: nil
        }
    }

    /// "Engine idling, 82% sure"
    var certainty: String {
        let sure = "\(Int(confidence * 100))% sure"
        guard !label.isEmpty, SoundCatalog.labelName(label) != sound.name else { return sure }
        return "\(SoundCatalog.labelName(label)), \(sure)"
    }
}

/// Turns the classifier's stream (a result every 0.75 s) into a readable history of what
/// happened around you. Labels are grouped into friendly sounds (dog_bark + dog = "Dog barking").
struct SurroundingsLog {
    /// A sound still being heard within this gap is the same, continuing happening.
    var continueWithin: TimeInterval = 6
    /// Heard again within this gap: count another occurrence on the same row.
    var repeatWithin: TimeInterval = 90
    var catalogConfidence = 0.6
    /// Sounds outside the catalog are a long tail of labels that misfire more often.
    var otherConfidence = 0.7
    /// While music or voices are loud the recognizer often calls part of them a cat, a door or
    /// an animal, so anything else must be clearer to count.
    var overMusicConfidence = 0.8
    /// Safety sounds are listed from one clear result; the rest need two of the last three.
    var safetyConfidence = 0.8
    var maxEntries = 2000
    /// Sounds the user marked as wrong. They're never listed.
    var muted: Set<String> = []
    /// Vehicle labels that together reach this are listed even when none passes alone (see
    /// VehicleSum). Real idling cars reach 1.0–2.0; a cooker's screech 0.63, background 0.5.
    var vehicleSumConfidence = 1.0
    private var confusions = LabelConfusions()

    private(set) var entries: [Happening] = []   // newest first
    /// Per sound, whether it passed in each of the last three results.
    private var evidence: [String: [Bool]] = [:]
    private var lastResult: Date?

    private static let ignored: Set<String> = ["silence", "breathing", "wind_noise_microphone"]

    /// Returns the sound IDs heard in this result, surest first.
    @discardableResult
    mutating func feed(_ confidences: [String: Double], source: SoundSource, at now: Date,
                       peakDb: Float? = nil) -> [String] {
        // A gap in results (the recognizer restarting) makes old evidence stale.
        if let last = lastResult, now.timeIntervalSince(last) > 2 { evidence = [:] }
        lastResult = now

        let musicPlaying = confidences.contains { SoundCatalog.musicAndVoiceLabels.contains($0.key) && $0.value >= 0.6 }
        var passed: [String: [String: Double]] = [:]
        for (label, confidence) in confidences where !Self.ignored.contains(label) {
            let sound = SoundCatalog.sound(forLabel: label, in: confidences)
            guard !muted.contains(sound.id) else { continue }
            var needed = sound.group == "Other" ? otherConfidence : catalogConfidence
            if musicPlaying && !SoundCatalog.musicAndVoiceLabels.contains(label) {
                needed = max(needed, overMusicConfidence)
            }
            guard confidence >= needed else { continue }
            passed[sound.id, default: [:]][label] = confidence
        }
        if !musicPlaying,
           let vehicle = VehicleSum.sound(in: confidences, passed: Set(passed.keys), threshold: vehicleSumConfidence),
           !muted.contains(vehicle.soundID) {
            passed[vehicle.soundID] = vehicle.labels
        }
        confusions.filter(&passed, at: now)
        for id in Set(evidence.keys).union(passed.keys) {
            let recent = ((evidence[id] ?? []) + [passed[id] != nil]).suffix(3)
            evidence[id] = recent.contains(true) ? Array(recent) : nil
        }
        let heard = passed.sorted { ($0.value.values.max() ?? 0) > ($1.value.values.max() ?? 0) }
            .map(\.key)
            .filter { id in
                let strongEnough = SoundCatalog.sound(id: id).group == "Safety"
                    && (passed[id]?.values.max() ?? 0) >= safetyConfidence
                return strongEnough || (evidence[id]?.filter { $0 }.count ?? 0) >= 2
            }
        for id in heard { note(id, source: source, at: now, labels: passed[id] ?? [:], peakDb: peakDb) }
        return heard
    }

    /// Records a sound, from the recognizer or detected another way (the whistle detector).
    mutating func note(_ soundID: String, source: SoundSource = .unknown, at now: Date, labels: [String: Double] = [:],
                       peakDb: Float? = nil) {
        if let i = entries.firstIndex(where: { $0.soundID == soundID }) {
            let gap = now.timeIntervalSince(entries[i].lastHeard)
            if gap <= continueWithin {
                entries[i].heardFor += gap
                entries[i].lastHeard = now
                if source != .unknown { entries[i].source = source }
                entries[i].labels.merge(labels, uniquingKeysWith: max)
                entries[i].raiseLoudness(to: peakDb, at: now)
                return
            }
            if gap <= repeatWithin {
                var entry = entries.remove(at: i)
                entry.lastHeard = now
                entry.occurrences += 1
                if entry.times.count < 30 { entry.times.append(now) }
                if source != .unknown { entry.source = source }
                entry.labels.merge(labels, uniquingKeysWith: max)
                entry.raiseLoudness(to: peakDb, at: now)
                entries.insert(entry, at: 0)
                return
            }
        }
        entries.insert(Happening(soundID: soundID, started: now, lastHeard: now, source: source,
                                 times: [now], labels: labels, loudestDb: peakDb, loudestAt: peakDb.map { _ in now }), at: 0)
        if entries.count > maxEntries { entries.removeLast() }
    }

    /// Forgets a sound the user marked as wrong.
    mutating func remove(_ soundID: String) {
        entries.removeAll { $0.soundID == soundID }
        evidence[soundID] = nil
    }

    /// Puts back a session's timeline after Earshot was closed. The recognizer's evidence starts
    /// fresh: the next sounds are new results.
    mutating func restore(_ saved: [Happening]) {
        clear()
        entries = Array(saved.prefix(maxEntries))
    }

    mutating func clear() {
        entries = []
        evidence = [:]
        lastResult = nil
        confusions.reset()
    }
}
