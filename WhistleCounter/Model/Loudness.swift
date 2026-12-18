import Foundation

/// How loud something was, in words people use.
enum LoudnessBand: Int, Codable, Comparable, CaseIterable {
    case quiet, moderate, loud, veryLoud

    var name: String {
        switch self {
        case .quiet: "Quiet"
        case .moderate: "Moderate"
        case .loud: "Loud"
        case .veryLoud: "Very loud"
        }
    }

    static func < (a: LoudnessBand, b: LoudnessBand) -> Bool { a.rawValue < b.rawValue }
}

/// Turns the pipeline's level (dB relative to the mic's full scale, dBFS) into a rough
/// sound level a person can picture.
///
/// The phone mic isn't calibrated, so this is approximate. With the audio session in
/// measurement mode (no automatic gain), an iPhone reaches full scale at roughly 110 dB SPL,
/// so we add 110. That puts a quiet bedroom (about -75 dBFS here) near 35 dB and normal
/// talking (about -45 dBFS) near 65 dB. Expect it to be off by 5 to 10 dB on any one phone.
enum Loudness {
    static let dbfsToSplOffset: Float = 110

    /// Band edges in approximate dB SPL: under 50 quiet, under 70 moderate, under 85 loud.
    private static let moderateFrom: Float = 50
    private static let loudFrom: Float = 70
    private static let veryLoudFrom: Float = 85

    static func approximateDb(dbfs: Float) -> Float { dbfs + dbfsToSplOffset }

    static func band(dbfs: Float) -> LoudnessBand {
        let db = approximateDb(dbfs: dbfs)
        if db >= veryLoudFrom { return .veryLoud }
        if db >= loudFrom { return .loud }
        if db >= moderateFrom { return .moderate }
        return .quiet
    }

    /// Rounded to the nearest 5 dB so it doesn't look more exact than it is.
    static func roundedDb(dbfs: Float) -> Int {
        Int((approximateDb(dbfs: dbfs) / 5).rounded()) * 5
    }

    /// "Loud, about 75 dB"
    static func describe(dbfs: Float) -> String {
        "\(band(dbfs: dbfs).name), about \(max(0, roundedDb(dbfs: dbfs))) dB"
    }
}

/// The loudest level over the last few seconds. The classifier judges 3 s windows, so a
/// sound it just reported happened somewhere in that span.
struct LoudnessWindow {
    var span: TimeInterval = 3
    private var readings: [(at: Date, dbfs: Float)] = []

    mutating func add(_ dbfs: Float, at now: Date) {
        readings.append((now, dbfs))
        readings.removeAll { now.timeIntervalSince($0.at) > span }
    }

    func peak(at now: Date) -> Float? {
        readings.filter { now.timeIntervalSince($0.at) <= span }.map(\.dbfs).max()
    }

    mutating func reset() { readings = [] }
}

extension Happening {
    /// Keeps the loudest level heard while this sound was going on.
    mutating func raiseLoudness(to dbfs: Float?, at now: Date) {
        guard let dbfs, dbfs > (loudestDb ?? -.infinity) else { return }
        loudestDb = dbfs
        loudestAt = now
    }

    /// "Loud, about 75 dB", or nil when no level was measured.
    var loudnessLine: String? { loudestDb.map(Loudness.describe(dbfs:)) }
}

extension SessionSummary {
    /// The loudest moment of a session: which sound, when, and how loud.
    struct Loudest: Codable, Equatable {
        let soundID: String
        let at: Date
        let dbfs: Float

        var sound: CatalogSound { SoundCatalog.sound(id: soundID) }

        /// "Dog barking at 2:13 AM, very loud"
        var line: String {
            "\(sound.name) at \(at.formatted(date: .omitted, time: .shortened)), \(Loudness.band(dbfs: dbfs).name.lowercased())"
        }

        static func find(in timeline: [Happening]) -> Loudest? {
            let loudest = timeline.filter { $0.loudestDb != nil }.max { $0.loudestDb! < $1.loudestDb! }
            guard let loudest, let dbfs = loudest.loudestDb else { return nil }
            return Loudest(soundID: loudest.soundID, at: loudest.loudestAt ?? loudest.started, dbfs: dbfs)
        }
    }
}
