import Foundation

/// What ListeningEngine does on top of counting when something is heard: save a sound clip,
/// send an alert to another phone, and keep track of how loud it was. Kept out of the engine
/// so each feature stays in its own files.
@MainActor
final class EventHooks {
    /// The clip starts this long before a sound is recognised and ends this long after.
    static let clipBefore: Double = 4
    static let clipAfter: Double = 6

    private let clips: ClipLibrary
    private let alerter: RemoteAlerter
    private let player: ClipPlayer
    private var tap: ClipTap?
    private var loudness = LoudnessWindow()
    /// Timeline rows already seen, so only new ones get a clip or an alert.
    private var seenHappenings: Set<Happening.ID> = []

    /// Nil means the app-wide one; tests pass their own.
    init(clips: ClipLibrary? = nil, alerter: RemoteAlerter? = nil, player: ClipPlayer? = nil) {
        self.clips = clips ?? .shared
        self.alerter = alerter ?? .shared
        self.player = player ?? .shared
    }

    /// Connects to the audio pipeline and the engine's Activity log.
    func attach(to pipeline: AudioPipeline, log: @escaping (String) -> Void) {
        tap = pipeline.clipTap
        pipeline.clipTap.setEnabled(clips.isEnabled)
        clips.onEnabledChange = { [weak tap = pipeline.clipTap] in tap?.setEnabled($0) }
        alerter.onLog = log
    }

    func sessionStarted() {
        seenHappenings = []
        loudness.reset()
        // Old clips also go at launch and with each new clip; this covers a phone left running for days.
        clips.cleanUp()
    }

    /// While a clip plays through the speaker the mic hears it too; those sounds aren't real.
    var ignoringPlayback: Bool { player.isPlayingOrEchoing() }

    // MARK: Loudness

    func levelChanged(_ reading: LevelReading, at now: Date = Date()) {
        loudness.add(reading.peakTotalDb, at: now)
    }

    /// The loudest level over the classifier's last window, for the sound it just reported.
    func recentPeakDb(at now: Date = Date()) -> Float? { loudness.peak(at: now) }

    // MARK: Events

    /// Call after the timeline changes. New rows get a clip, and safety sounds an alert.
    func timelineUpdated(_ timeline: [Happening], at now: Date = Date()) {
        let fresh = timeline.filter { !seenHappenings.contains($0.id) }
        guard !fresh.isEmpty else { return }
        seenHappenings.formUnion(fresh.map(\.id))
        for happening in fresh {
            captureClip(of: happening.soundID, happeningID: happening.id, at: now)
            if happening.sound.group == "Safety" {
                alerter.notify(.safety(happening.sound, at: now))
            }
        }
    }

    /// Call when a tracker counts a sound. `alarm` when that count started the alarm.
    func trackerCounted(_ tracker: Tracker, alarm: Bool, happeningID: Happening.ID?, at now: Date = Date()) {
        captureClip(of: tracker.soundID, happeningID: happeningID, at: now)
        alerter.notify(.tracked(tracker, alarm: alarm, at: now))
    }

    /// For the session summary: each timeline row's clip.
    var clipIDsByHappening: [UUID: UUID] { clips.clipIDsByHappening }

    private func captureClip(of soundID: String, happeningID: UUID?, at now: Date) {
        guard let tap, clips.reserveCapture(of: soundID, at: now) else { return }
        let directory = clips.directory
        tap.capture(before: Self.clipBefore, after: Self.clipAfter) { [clips] samples, sampleRate in
            guard !samples.isEmpty else { return }
            let saved = ClipLibrary.encode(samples, sampleRate: sampleRate, soundID: soundID,
                                           happeningID: happeningID, at: now, into: directory)
            guard let saved else { return }
            Task { @MainActor in clips.add(saved) }
        }
    }
}
