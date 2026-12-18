import Foundation

/// The saved sound clips: on/off setting, the files in Application Support/Clips, and their
/// clean-up. Clips are off by default, never leave the phone and are left out of backups.
@Observable @MainActor
final class ClipLibrary {
    static let shared = ClipLibrary(directory: defaultDirectory, defaults: .standard)

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Clips", isDirectory: true)
    }

    /// Newest first.
    private(set) var clips: [ClipInfo] = []

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.enabled)
            onEnabledChange?(isEnabled)
        }
    }

    /// Clips older than this are deleted: 1, 7 or 30 days.
    var retentionDays: Int {
        didSet {
            defaults.set(retentionDays, forKey: Keys.retentionDays)
            cleanUp()
        }
    }

    /// Lets the audio pipeline start or free its rolling buffer.
    @ObservationIgnored var onEnabledChange: ((Bool) -> Void)?

    let directory: URL
    let policy: ClipPolicy
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var lastCaptured: [String: Date] = [:]

    private enum Keys {
        static let enabled = "clips.enabled"
        static let retentionDays = "clips.retentionDays"
    }

    init(directory: URL, defaults: UserDefaults, policy: ClipPolicy = ClipPolicy()) {
        self.directory = directory
        self.defaults = defaults
        self.policy = policy
        isEnabled = defaults.bool(forKey: Keys.enabled)
        let savedDays = defaults.integer(forKey: Keys.retentionDays)
        retentionDays = ClipPolicy.retentionChoices.contains(savedDays) ? savedDays : ClipPolicy.defaultRetentionDays
        prepareDirectory()
        clips = loadIndex()
        cleanUp()
        // Only at launch: later on, a file may be mid-write before its clip is added.
        removeStrayFiles()
    }

    // MARK: Reading

    var totalBytes: Int { clips.reduce(0) { $0 + $1.bytes } }

    /// "12 clips, 480 KB"
    var storageLine: String {
        guard !clips.isEmpty else { return "No clips saved" }
        let size = ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
        return "\(clips.count) \(clips.count == 1 ? "clip" : "clips"), \(size)"
    }

    func url(for clip: ClipInfo) -> URL { directory.appendingPathComponent(clip.fileName) }

    /// The clip, if it hasn't been deleted since.
    func clip(id: UUID?) -> ClipInfo? {
        guard let id else { return nil }
        return clips.first { $0.id == id }
    }

    func clip(forHappening id: UUID) -> ClipInfo? {
        clips.last { $0.happeningID == id }   // the earliest one, as clips are newest first
    }

    /// The first clip of each timeline row, for linking a session summary to its clips.
    var clipIDsByHappening: [UUID: UUID] {
        var result: [UUID: UUID] = [:]
        for clip in clips.reversed() {
            if let happening = clip.happeningID, result[happening] == nil { result[happening] = clip.id }
        }
        return result
    }

    // MARK: Saving

    /// Says whether to record a clip of this sound now, and if so counts it against the
    /// once-a-minute limit straight away so a quick repeat doesn't start a second one.
    func reserveCapture(of soundID: String, at now: Date) -> Bool {
        guard isEnabled, policy.shouldCapture(soundID, at: now, lastCaptured: lastCaptured) else { return false }
        lastCaptured[soundID] = now
        return true
    }

    /// Encodes the samples to a file. Runs off the main thread; returns the saved clip.
    nonisolated static func encode(_ samples: [Float], sampleRate: Double, soundID: String,
                                   happeningID: UUID?, at date: Date, into directory: URL) -> ClipInfo? {
        let info = ClipInfo(id: UUID(), soundID: soundID, happeningID: happeningID, at: date, bytes: 0)
        let url = directory.appendingPathComponent(info.fileName)
        do {
            try ClipEncoder.write(samples, sampleRate: sampleRate, to: url)
        } catch {
            EventRecorder.shared.record("clipFailed", ["sound": soundID, "message": error.localizedDescription])
            return nil
        }
        var saved = info
        saved.bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return saved
    }

    /// Adds a clip whose file has been written, then trims to the limits.
    func add(_ clip: ClipInfo) {
        // "Delete all" may have run while this one was being written.
        guard FileManager.default.fileExists(atPath: url(for: clip).path) else { return }
        clips.insert(clip, at: 0)
        cleanUp()
        saveIndex()
    }

    // MARK: Deleting

    /// Deletes expired clips and the oldest ones beyond the count and size caps.
    func cleanUp(now: Date = Date()) {
        let doomed = policy.clipsToDelete(clips, now: now, retentionDays: retentionDays)
        guard !doomed.isEmpty else { return }
        let doomedIDs = Set(doomed.map(\.id))
        for clip in doomed { try? FileManager.default.removeItem(at: url(for: clip)) }
        clips.removeAll { doomedIDs.contains($0.id) }
        saveIndex()
    }

    func deleteAll() {
        for clip in clips { try? FileManager.default.removeItem(at: url(for: clip)) }
        clips = []
        lastCaptured = [:]
        removeStrayFiles()
        saveIndex()
    }

    // MARK: Files

    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    private func prepareDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // "Clips stay on this phone": keep them out of iCloud and computer backups too.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = directory
        try? url.setResourceValues(values)
    }

    /// Drops index entries whose file is gone (deleted by hand, or a failed write).
    private func loadIndex() -> [ClipInfo] {
        guard let data = try? Data(contentsOf: indexURL),
              let saved = try? JSONDecoder().decode([ClipInfo].self, from: data) else { return [] }
        return saved.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
    }

    private func saveIndex() {
        try? JSONEncoder().encode(clips).write(to: indexURL, options: .atomic)
    }

    private func removeStrayFiles() {
        let known = Set(clips.map(\.fileName))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in files where name.hasSuffix(".m4a") && !known.contains(name) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}
