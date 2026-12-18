import Foundation

/// The taught sounds for the UI, kept in step with the store on disk and the live detector.
@Observable @MainActor
final class TaughtSoundLibrary {
    static let shared = TaughtSoundLibrary()

    private(set) var sounds: [TaughtSound] = TaughtSoundStore.shared.all()

    func sound(id: String) -> TaughtSound? { sounds.first { $0.id == id } }

    /// Saves a new or retrained sound with its fingerprints and starts listening for it.
    func save(_ sound: TaughtSound, templates: [SoundTemplate], engine: ListeningEngine) throws {
        try TaughtSoundStore.shared.save(sound, fingerprint: TaughtFingerprint(templates: templates))
        refresh(engine)
    }

    func rename(_ sound: TaughtSound, to name: String, engine: ListeningEngine) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var renamed = sound
        renamed.name = trimmed
        try TaughtSoundStore.shared.save(renamed)
        refresh(engine)
    }

    /// Forgets the sound and stops counting it. Old timeline rows show it as "Deleted sound".
    func delete(_ sound: TaughtSound, engine: ListeningEngine) {
        for tracker in engine.trackers where tracker.soundID == sound.id { engine.removeTracker(tracker.id) }
        TaughtSoundStore.shared.delete(sound.uuid)
        refresh(engine)
    }

    private func refresh(_ engine: ListeningEngine) {
        sounds = TaughtSoundStore.shared.all()
        engine.pipeline.teachTap.update(models: TaughtSoundStore.shared.models())
        // Trackers look their name up from the store; reassigning makes their rows redraw.
        let trackers = engine.trackers
        engine.trackers = trackers
    }
}

/// Records one clip from the live pipeline for teaching, with a countdown the UI can show.
@Observable @MainActor
final class ClipRecorder {
    private(set) var isRecording = false
    private(set) var startedAt = Date()
    private(set) var maxSeconds = 6.0
    @ObservationIgnored private let tap: TeachTap

    init(tap: TeachTap) {
        self.tap = tap
    }

    /// Records until `maxSeconds` pass or `stop()` is called.
    func record(maxSeconds: Double) async -> CapturedClip {
        self.maxSeconds = maxSeconds
        startedAt = Date()
        isRecording = true
        defer { isRecording = false }
        // If the mic delivers no frames (it was stopped), end on time anyway.
        let watchdog = Task { [tap] in
            try? await Task.sleep(for: .seconds(maxSeconds + 1))
            if !Task.isCancelled { tap.endCapture() }
        }
        defer { watchdog.cancel() }
        return await withCheckedContinuation { continuation in
            tap.beginCapture(maxSeconds: maxSeconds) { continuation.resume(returning: $0) }
        }
    }

    func stop() {
        guard isRecording else { return }
        tap.endCapture()
    }
}
