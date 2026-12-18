import AVFoundation
import Foundation
import Observation

/// What to play to settle a barking dog.
enum CalmingChoice: String, Codable, CaseIterable {
    case brownNoise, softTone, file

    var title: String {
        switch self {
        case .brownNoise: "Soft brown noise"
        case .softTone: "Gentle tone"
        case .file: "Your own sound"
        }
    }
}

/// One dog-barking tracker's calming settings. Off by default.
struct CalmingSettings: Codable, Equatable {
    var isOn = false
    var choice = CalmingChoice.brownNoise
    var seconds = 30
    /// At most one play in this many minutes.
    var gapMinutes = 5
    /// The copied file's name inside the app, when `choice` is `.file`.
    var fileName: String?
    var fileTitle: String?

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = CalmingSettings()
        isOn = try container.decodeIfPresent(Bool.self, forKey: .isOn) ?? defaults.isOn
        choice = (try? container.decodeIfPresent(CalmingChoice.self, forKey: .choice)) ?? defaults.choice
        seconds = try container.decodeIfPresent(Int.self, forKey: .seconds) ?? defaults.seconds
        gapMinutes = try container.decodeIfPresent(Int.self, forKey: .gapMinutes) ?? defaults.gapMinutes
        fileName = try container.decodeIfPresent(String.self, forKey: .fileName)
        fileTitle = try container.decodeIfPresent(String.self, forKey: .fileTitle)
    }
}

/// When to play: once barking passes the tracker's rule, never over an alarm, and not too often.
enum CalmingRule {
    static func shouldPlay(mode: AlertMode, count: Int, alarmRinging: Bool, lastPlayed: Date?,
                           gapMinutes: Int, now: Date) -> Bool {
        guard !alarmRinging else { return false }
        if let target = mode.target, count < target { return false }
        guard let lastPlayed else { return true }
        return now.timeIntervalSince(lastPlayed) >= Double(gapMinutes) * 60
    }
}

/// Plays the calming sound. Shares the app's audio session, which is already set up for
/// playing while recording, so it works with the phone locked like the alarm does.
@Observable @MainActor
final class CalmingSound {
    static let shared = CalmingSound()

    private(set) var settings: [UUID: CalmingSettings] = CalmingSound.loadSettings()
    private(set) var playingFor: UUID?
    @ObservationIgnored private var lastPlayed: [UUID: Date] = [:]
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var stopTask: Task<Void, Never>?

    func settings(for trackerID: UUID) -> CalmingSettings { settings[trackerID] ?? CalmingSettings() }

    func update(_ value: CalmingSettings, for trackerID: UUID) {
        settings[trackerID] = value
        UserDefaults.standard.set(try? JSONEncoder().encode(settings.mapKeys(\.uuidString)), forKey: Self.key)
    }

    /// Called for each counted bark.
    func trackerFired(_ tracker: Tracker, alarmRinging: Bool, now: Date = Date()) {
        let config = settings(for: tracker.id)
        guard config.isOn, CalmingRule.shouldPlay(mode: tracker.mode, count: tracker.count, alarmRinging: alarmRinging,
                                                  lastPlayed: lastPlayed[tracker.id], gapMinutes: config.gapMinutes,
                                                  now: now) else { return }
        lastPlayed[tracker.id] = now
        play(config, for: tracker.id)
    }

    /// Plays now, ignoring the rule: the "Try it" button.
    func play(_ config: CalmingSettings, for trackerID: UUID) {
        stop()
        guard let player = makePlayer(config) else { return }
        player.numberOfLoops = -1
        player.volume = 0
        player.play()
        player.setVolume(0.6, fadeDuration: 2)
        self.player = player
        playingFor = trackerID
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(3, config.seconds) - 2))
            guard !Task.isCancelled else { return }
            player.setVolume(0, fadeDuration: 2)
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    /// Stops straight away, e.g. when an alarm starts ringing.
    func stop() {
        stopTask?.cancel()
        stopTask = nil
        player?.stop()
        player = nil
        playingFor = nil
    }

    private func makePlayer(_ config: CalmingSettings) -> AVAudioPlayer? {
        switch config.choice {
        case .brownNoise: return try? AVAudioPlayer(data: CalmingAudio.brownNoiseWav())
        case .softTone: return try? AVAudioPlayer(data: CalmingAudio.softToneWav())
        case .file:
            guard let name = config.fileName else { return nil }
            return try? AVAudioPlayer(contentsOf: CalmingFiles.folder.appendingPathComponent(name))
        }
    }

    private static let key = "calmingSounds.v1"

    private static func loadSettings() -> [UUID: CalmingSettings] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([String: CalmingSettings].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
    }
}

/// Audio files the user picked, copied into the app so they keep working after the original moves.
enum CalmingFiles {
    static var folder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CalmingSounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Copies a picked file in, replacing the tracker's previous one. Returns the stored name.
    static func importFile(_ source: URL, for trackerID: UUID) throws -> String {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let name = trackerID.uuidString + (source.pathExtension.isEmpty ? "" : "." + source.pathExtension)
        let destination = folder.appendingPathComponent(name)
        for old in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where old.hasPrefix(trackerID.uuidString) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
        }
        try FileManager.default.copyItem(at: source, to: destination)
        return name
    }
}

private extension Dictionary {
    func mapKeys<T: Hashable>(_ transform: (Key) -> T) -> [T: Value] {
        Dictionary<T, Value>(uniqueKeysWithValues: map { (transform($0.key), $0.value) })
    }
}
