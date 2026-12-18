import Foundation

/// Whistle detector settings tuned to one cooker from a recording of its real whistles.
struct CookerCalibration: Codable, Equatable {
    var pitchHz: Double
    var bandLowHz: Double
    var bandHighHz: Double
    var pitchTolerance: Float
    var minWhistleSeconds: Double
    var sensitivityDb: Double
    var calibratedAt = Date()

    var band: ClosedRange<Double> { bandLowHz...bandHighHz }

    /// The settings without their own slider. Sensitivity and shortest whistle go through the
    /// engine's existing sliders, so the user can still adjust them afterwards.
    func apply(to settings: inout DetectorSettings) {
        settings.band = band
        settings.pitchTolerance = pitchTolerance
    }
}

/// What one recording says about the cooker's whistle.
struct WhistleMeasurement: Equatable {
    var pitchHz: Double
    /// Typical distance of the pitch from its median, as a fraction of it.
    var pitchSpread: Double
    /// Length of the longest whistle in the recording.
    var seconds: Double
    /// How far the whistle stood above the room's level.
    var riseDb: Double
}

/// The calibration maths. Every output is clamped to a range that keeps the detector's
/// protections working: e.g. the shortest whistle never drops below 0.7 s, which keeps smoke
/// alarm beeps (0.5 s plus echo) from counting.
enum CookerCalibrator {
    static let pitchRange: ClosedRange<Double> = 800...7000
    static let bandLimits: ClosedRange<Double> = 1000...8000
    /// The band spans this factor either side of the whistle's pitch.
    static let bandFactor = 1.8
    /// Never stricter than the standard 0.12: a clean recording mustn't make a real whistle's wobble fail.
    static let toleranceRange: ClosedRange<Double> = 0.12...0.2
    static let minWhistleRange: ClosedRange<Double> = 0.7...1.5
    static let sensitivityRange: ClosedRange<Double> = 8...20

    /// A frame this far above the recording's quiet level may be part of a whistle.
    static let loudAboveFloorDb: Float = 8
    /// Frames within this fraction of the median pitch count as the same held note.
    static let steadyFraction: Float = 0.12
    /// Gaps shorter than this don't split a whistle in two.
    static let maxGapSeconds = 0.25
    static let minMeasuredSeconds = 0.4

    /// Nil when the recording has no steady, loud note long enough to be a whistle.
    static func measure(_ clip: CapturedClip) -> WhistleMeasurement? {
        let frames = clip.frames
        guard frames.count > 4 else { return nil }
        let quiet = frames.map(\.levelDb).percentile(0.15)
        let loud = frames.map { $0.levelDb >= quiet + loudAboveFloorDb }
        let loudPitches = frames.indices.filter { loud[$0] }.map { frames[$0].dominantHz }
        guard !loudPitches.isEmpty else { return nil }
        let typical = loudPitches.percentile(0.5)
        let whistleFrames = frames.indices.map { i in
            loud[i] && abs(frames[i].dominantHz - typical) <= typical * steadyFraction
        }
        guard let run = longestRun(whistleFrames, maxGap: Int(maxGapSeconds / clip.frameSeconds)) else { return nil }
        let seconds = Double(run.count) * clip.frameSeconds
        guard seconds >= minMeasuredSeconds else { return nil }

        let inRun = run.filter { whistleFrames[$0] }.map { frames[$0] }
        let pitch = inRun.map(\.dominantHz).percentile(0.5)
        let spread = inRun.map { abs($0.dominantHz - pitch) / pitch }.percentile(0.5)
        let levelRise = inRun.map(\.levelDb).percentile(0.5) - quiet
        let bandRise = inRun.map(\.bandDb).percentile(0.5) - frames.map(\.bandDb).percentile(0.15)
        return WhistleMeasurement(pitchHz: Double(pitch), pitchSpread: Double(spread), seconds: seconds,
                                  riseDb: Double(max(levelRise, bandRise)))
    }

    /// Nil when no measurement has a pitch a cooker whistle could have.
    static func calibrate(_ measurements: [WhistleMeasurement]) -> CookerCalibration? {
        let usable = measurements.filter { pitchRange.contains($0.pitchHz) }
        guard !usable.isEmpty else { return nil }
        let pitch = median(usable.map(\.pitchHz))
        let low = (pitch / bandFactor).clamped(to: bandLimits)
        let high = (pitch * bandFactor).clamped(to: bandLimits)
        return CookerCalibration(
            pitchHz: pitch, bandLowHz: low, bandHighHz: high,
            // Room for a wobble 2.5 times the one measured, within the safe range.
            pitchTolerance: Float((2.5 * (usable.map(\.pitchSpread).max() ?? 0)).clamped(to: toleranceRange)),
            // Counting starts at 60% of the shortest whistle heard, so a slightly short one still counts.
            minWhistleSeconds: (((0.6 * (usable.map(\.seconds).min() ?? 1.5)) * 10).rounded() / 10)
                .clamped(to: minWhistleRange),
            // Need 40% of the rise this cooker made, so a quieter whistle from another room still counts.
            sensitivityDb: (0.4 * (usable.map(\.riseDb).min() ?? 30)).rounded().clamped(to: sensitivityRange)
        )
    }

    /// Indices of the longest stretch of `true`, allowing gaps of up to `maxGap` falses inside it.
    static func longestRun(_ flags: [Bool], maxGap: Int) -> ClosedRange<Int>? {
        var best: ClosedRange<Int>?
        var start: Int?
        var lastTrue = -1
        for (i, flag) in flags.enumerated() where flag {
            if start == nil || i - lastTrue - 1 > maxGap { start = i }
            lastTrue = i
            if let begin = start, (best?.count ?? 0) < i - begin + 1 { best = begin...i }
        }
        return best
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}

/// The saved calibration, if the user has tuned Earshot to their cooker.
enum CookerCalibrationStore {
    private static let key = "cookerCalibration"

    static func load(from defaults: UserDefaults = .standard) -> CookerCalibration? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(CookerCalibration.self, from: data)
    }

    static func save(_ calibration: CookerCalibration, to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(calibration), forKey: key)
    }

    static func clear(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
