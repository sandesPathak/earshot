import AVFoundation

/// Plays one saved clip at a time through the speaker.
///
/// While Earshot is listening, the audio session is already `.playAndRecord` with
/// `.defaultToSpeaker`, so playback just starts and listening carries on. When it isn't
/// listening, the session is switched to plain playback for the clip and released after.
@Observable @MainActor
final class ClipPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = ClipPlayer()

    private(set) var playingID: UUID?
    /// When the last clip stopped, so sounds from the speaker aren't taken for real ones.
    private(set) var stoppedAt: Date = .distantPast
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ownsSession = false

    /// The classifier judges 3 s windows, so a clip's sound lingers in its results a little after it ends.
    static let echoSeconds: TimeInterval = 3

    /// True while a clip plays and for a moment after.
    func isPlayingOrEchoing(at now: Date = Date()) -> Bool {
        playingID != nil || now.timeIntervalSince(stoppedAt) < Self.echoSeconds
    }

    func toggle(_ clip: ClipInfo, listening: Bool) {
        if playingID == clip.id { stop() } else { play(clip, listening: listening) }
    }

    func play(_ clip: ClipInfo, listening: Bool) {
        stop()
        do {
            if !listening { try borrowSession() }
            let player = try AVAudioPlayer(contentsOf: ClipLibrary.shared.url(for: clip))
            player.delegate = self
            player.volume = 1
            guard player.play() else { throw CocoaError(.fileReadUnknown) }
            self.player = player
            playingID = clip.id
        } catch {
            EventRecorder.shared.record("clipPlayFailed", ["message": error.localizedDescription])
            releaseSession()
        }
    }

    func stop() {
        guard let player else { return }
        player.stop()
        finished()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finishedPlayer = ObjectIdentifier(player)
        Task { @MainActor in
            guard let current = self.player, ObjectIdentifier(current) == finishedPlayer else { return }
            self.finished()
        }
    }

    private func finished() {
        player = nil
        playingID = nil
        stoppedAt = Date()
        releaseSession()
    }

    private func borrowSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        ownsSession = true
    }

    /// Only lets go of a session it set up. If listening started meanwhile, the mic owns the
    /// session now (it switched it to `.playAndRecord`), so it's left alone.
    private func releaseSession() {
        guard ownsSession else { return }
        ownsSession = false
        let session = AVAudioSession.sharedInstance()
        guard session.category == .playback else { return }
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}
