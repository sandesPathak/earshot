import Foundation

/// One saved sound clip: a few seconds of audio around a sound Earshot noticed.
struct ClipInfo: Codable, Identifiable, Equatable {
    let id: UUID
    let soundID: String
    /// The timeline row it belongs to. Only meaningful during the session that made it.
    let happeningID: UUID?
    /// When the sound was noticed (the clip starts a few seconds earlier).
    let at: Date
    var bytes: Int

    var fileName: String { "\(id.uuidString).m4a" }
    var sound: CatalogSound { SoundCatalog.sound(id: soundID) }
}

/// The rules for when to save a clip and when to delete one. Kept free of files and audio
/// so they can be tested on their own.
struct ClipPolicy {
    /// At most one clip per sound in this time, so a barking dog doesn't fill the phone.
    var minGapPerSound: TimeInterval = 60
    var maxClips = 200
    var maxBytes = 100 * 1024 * 1024

    static let retentionChoices = [1, 7, 30]
    static let defaultRetentionDays = 7

    /// Whether a new clip of this sound may be saved now, given when each sound was last clipped.
    func shouldCapture(_ soundID: String, at now: Date, lastCaptured: [String: Date]) -> Bool {
        guard let last = lastCaptured[soundID] else { return true }
        return now.timeIntervalSince(last) >= minGapPerSound
    }

    /// Clips older than the retention period, plus the oldest ones beyond the count or size cap.
    func clipsToDelete(_ clips: [ClipInfo], now: Date, retentionDays: Int) -> [ClipInfo] {
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86_400)
        let expired = clips.filter { $0.at < cutoff }
        var kept = clips.filter { $0.at >= cutoff }.sorted { $0.at > $1.at }   // newest first
        var overCap: [ClipInfo] = []
        var totalBytes = kept.reduce(0) { $0 + $1.bytes }
        while let oldest = kept.last, kept.count > maxClips || totalBytes > maxBytes {
            overCap.append(oldest)
            totalBytes -= oldest.bytes
            kept.removeLast()
        }
        return expired + overCap
    }
}
