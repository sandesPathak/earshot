import Foundation

/// A sound the user taught Earshot: its name and look, and how its self-test went.
/// The fingerprints live in a separate file (TaughtFingerprint) so listing sounds stays cheap.
struct TaughtSound: Codable, Identifiable, Hashable {
    /// Sound ids of taught sounds look like "taught:<uuid>", next to "label:<name>" and catalog ids.
    static let idPrefix = "taught:"

    var uuid = UUID()
    var name: String
    var symbol: String
    var tint: UInt32
    var threshold: Float = SoundTeacher.baseThreshold
    var exampleCount = 0
    var recognised = 0
    var falseMatches = 0
    var createdAt = Date()
    var trainedAt = Date()

    var id: String { Self.idPrefix + uuid.uuidString }

    var catalogSound: CatalogSound {
        CatalogSound(id: id, name: name, unit: ("time", "times"), symbol: symbol, tint: tint, labels: [],
                     group: "Yours", defaultMode: .everyTime, suggestable: false)
    }

    /// Takes the fingerprint's threshold and self-test numbers.
    mutating func apply(_ outcome: TeachingOutcome) {
        threshold = outcome.threshold
        exampleCount = outcome.total
        recognised = outcome.recognised
        falseMatches = outcome.falseMatches
        trainedAt = Date()
    }

    static func uuid(fromSoundID soundID: String) -> UUID? {
        guard soundID.hasPrefix(idPrefix) else { return nil }
        return UUID(uuidString: String(soundID.dropFirst(idPrefix.count)))
    }

    /// Shown in place of a taught sound that has since been deleted (old timeline rows, trackers).
    static func deletedPlaceholder(id: String) -> CatalogSound {
        CatalogSound(id: id, name: "Deleted sound", unit: ("time", "times"), symbol: "waveform", tint: 0x8E8E93,
                     labels: [], group: "Yours", defaultMode: .silent, suggestable: false)
    }

    /// Icons offered when teaching: things around a home that beep, ring or chime.
    static let symbols = [
        "bell.fill", "washer.fill", "dryer.fill", "microwave.fill", "oven.fill", "dishwasher.fill",
        "cooktop.fill", "refrigerator.fill", "alarm.fill", "timer", "phone.fill", "door.left.hand.open",
        "car.fill", "bird.fill", "pawprint.fill", "music.note", "speaker.wave.2.fill", "waveform",
    ]

    /// Apple system colours: orange, blue, pink, green, red, purple, teal, indigo.
    static let tints: [UInt32] = [0xFF9500, 0x007AFF, 0x30B0C7, 0x34C759, 0xFF3B30, 0x5E5CE6, 0x00C7BE, 0x64748B]
    /// Spoken names for `tints`, in the same order, for VoiceOver.
    static let tintNames = ["Orange", "Blue", "Pink", "Green", "Red", "Purple", "Teal", "Indigo"]
}

/// The learned fingerprints of one taught sound.
struct TaughtFingerprint: Codable, Equatable {
    var version = 1
    var templates: [SoundTemplate]
}

extension CatalogSound {
    var isTaught: Bool { id.hasPrefix(TaughtSound.idPrefix) }
}

/// Taught sounds on disk, in Application Support/TaughtSounds: `<uuid>.json` holds the
/// definition and `<uuid>.fingerprint.json` the fingerprints. Thread-safe, because
/// SoundCatalog resolves taught ids from wherever it is asked.
final class TaughtSoundStore: @unchecked Sendable {
    /// Swapped for a temporary folder in tests.
    nonisolated(unsafe) static var shared = TaughtSoundStore(directory: defaultDirectory)

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("TaughtSounds", isDirectory: true)
    }

    let directory: URL
    private let lock = NSLock()
    private var cache: [UUID: TaughtSound]?

    init(directory: URL) {
        self.directory = directory
    }

    /// Every taught sound, oldest first.
    func all() -> [TaughtSound] {
        locked { definitions().values.sorted { $0.createdAt < $1.createdAt } }
    }

    func sound(id soundID: String) -> TaughtSound? {
        guard let uuid = TaughtSound.uuid(fromSoundID: soundID) else { return nil }
        return locked { definitions()[uuid] }
    }

    /// What SoundCatalog shows for a "taught:" id.
    func catalogSound(id soundID: String) -> CatalogSound {
        sound(id: soundID)?.catalogSound ?? TaughtSound.deletedPlaceholder(id: soundID)
    }

    func fingerprint(for uuid: UUID) -> TaughtFingerprint? {
        guard let data = try? Data(contentsOf: fingerprintURL(uuid)) else { return nil }
        return try? JSONDecoder().decode(TaughtFingerprint.self, from: data)
    }

    /// Saves the definition, and the fingerprints when given (a rename passes none).
    func save(_ sound: TaughtSound, fingerprint: TaughtFingerprint? = nil) throws {
        try locked {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if let fingerprint {
                try JSONEncoder().encode(fingerprint).write(to: fingerprintURL(sound.uuid), options: .atomic)
            }
            try JSONEncoder().encode(sound).write(to: definitionURL(sound.uuid), options: .atomic)
            var all = definitions()
            all[sound.uuid] = sound
            cache = all
        }
    }

    func delete(_ uuid: UUID) {
        locked {
            try? FileManager.default.removeItem(at: definitionURL(uuid))
            try? FileManager.default.removeItem(at: fingerprintURL(uuid))
            cache?[uuid] = nil
        }
    }

    /// Everything the live detector needs. Sounds whose fingerprint is missing are skipped.
    func models() -> [TaughtSoundModel] {
        all().compactMap { sound in
            guard let fingerprint = fingerprint(for: sound.uuid), !fingerprint.templates.isEmpty else { return nil }
            return TaughtSoundModel(soundID: sound.id, templates: fingerprint.templates, threshold: sound.threshold)
        }
    }

    // MARK: Files

    private func definitionURL(_ uuid: UUID) -> URL { directory.appendingPathComponent("\(uuid.uuidString).json") }

    private func fingerprintURL(_ uuid: UUID) -> URL {
        directory.appendingPathComponent("\(uuid.uuidString).fingerprint.json")
    }

    /// Call with the lock held. Reads the folder once, then serves from memory.
    private func definitions() -> [UUID: TaughtSound] {
        if let cache { return cache }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var loaded: [UUID: TaughtSound] = [:]
        for file in files where file.pathExtension == "json" && !file.lastPathComponent.contains(".fingerprint.") {
            guard let data = try? Data(contentsOf: file),
                  let sound = try? JSONDecoder().decode(TaughtSound.self, from: data) else { continue }
            loaded[sound.uuid] = sound
        }
        cache = loaded
        return loaded
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}
