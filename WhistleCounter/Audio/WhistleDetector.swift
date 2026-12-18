import Foundation

struct DetectorSettings: Equatable {
    /// Where to look for the whistle; "Learn my cooker" can narrow it around this cooker's pitch.
    var band: ClosedRange<Double> = AudioPipeline.whistleBand
    /// How far above the room's background level the band must rise to count as "loud".
    var sensitivityDb: Float = 15
    /// A sound must stay loud this long before it counts as a whistle. Real cooker whistles
    /// last 1–4 s; smoke-alarm beeps are 0.5 s (plus room echo), so 0.9 s keeps them out.
    var minWhistleSeconds: Double = 0.9
    /// Most loud frames must sit within this fraction of the typical pitch. A whistle holds one
    /// note; speech and music jump between notes.
    var pitchTolerance: Float = 0.12
    var minSteadyShare: Float = 0.6
    /// At least this share of all sound energy must be in the whistle band (filters out talking, clatter).
    var minBandRatio: Float = 0.35
    /// Short dips shorter than this don't reset a whistle that's starting. Real smoke alarms beep
    /// 0.5 s on, 0.5 s off, but room echo leaves only 0.15–0.2 s of quiet between beeps, so a
    /// longer allowance joined the beeps into one "whistle" (TestSounds/real).
    var maxGapSeconds: Double = 0.12
    /// The whistle is over after this much quiet.
    var endQuietSeconds: Double = 0.5
    /// After a whistle ends, ignore everything for this long so one whistle never counts twice.
    var cooldownSeconds: Double = 2.0
}

/// Frame-by-frame state machine: idle → rising → whistling → cooldown → idle.
/// Counts one whistle when a loud, high-pitched sound lasts long enough.
final class WhistleDetector {
    private enum Phase {
        case idle
        case rising(loud: Double, gap: Double, pitches: [Float])
        case whistling(quiet: Double)
        case cooldown(remaining: Double)
    }

    var settings: DetectorSettings
    private(set) var noiseFloorDb: Float?
    private var phase: Phase = .idle

    init(settings: DetectorSettings = DetectorSettings()) {
        self.settings = settings
    }

    var isWhistling: Bool {
        if case .whistling = phase { return true }
        return false
    }

    var thresholdDb: Float? { noiseFloorDb.map { $0 + settings.sensitivityDb } }

    /// Feed one frame. Returns true exactly once per whistle, at the moment it is confirmed.
    func process(_ frame: SpectrumFrame, dt: Double) -> Bool {
        guard let threshold = thresholdDb else {
            noiseFloorDb = frame.bandDb
            return false
        }
        let loud = frame.bandDb > threshold && frame.bandRatio >= settings.minBandRatio

        switch phase {
        case .idle:
            if loud {
                phase = .rising(loud: dt, gap: 0, pitches: [frame.peakHz])
            } else {
                updateNoiseFloor(with: frame.bandDb, dt: dt)
            }

        case let .rising(loudTime, gapTime, pitches):
            if loud {
                let total = loudTime + dt
                // Keep only the most recent stretch the length of a minimum whistle.
                let keep = max(1, Int(settings.minWhistleSeconds / dt))
                let recent = Array((pitches + [frame.peakHz]).suffix(keep))
                if total >= settings.minWhistleSeconds && isSteady(recent) {
                    phase = .whistling(quiet: 0)
                    return true
                }
                phase = .rising(loud: total, gap: 0, pitches: recent)
            } else {
                let gap = gapTime + dt
                phase = gap > settings.maxGapSeconds ? .idle : .rising(loud: loudTime, gap: gap, pitches: pitches)
            }

        case let .whistling(quietTime):
            let quiet = loud ? 0 : quietTime + dt
            phase = quiet >= settings.endQuietSeconds
                ? .cooldown(remaining: settings.cooldownSeconds)
                : .whistling(quiet: quiet)

        case let .cooldown(remainingTime):
            let remaining = loud ? settings.cooldownSeconds : remainingTime - dt
            phase = remaining <= 0 ? .idle : .cooldown(remaining: remaining)
        }
        return false
    }

    /// True when most pitches sit close to their median: one held note.
    private func isSteady(_ pitches: [Float]) -> Bool {
        guard !pitches.isEmpty else { return false }
        let median = pitches.sorted()[pitches.count / 2]
        let close = pitches.filter { abs($0 - median) <= median * settings.pitchTolerance }.count
        return Float(close) / Float(pitches.count) >= settings.minSteadyShare
    }

    func reset() {
        phase = .idle
        noiseFloorDb = nil
    }

    /// Follows the room's background level: drops quickly when it gets quieter, rises slowly
    /// so a building sound isn't absorbed into the "background".
    private func updateNoiseFloor(with db: Float, dt: Double) {
        guard let floor = noiseFloorDb else { return }
        let timeConstant = db < floor ? 0.5 : 4.0
        let alpha = Float(min(1, dt / timeConstant))
        noiseFloorDb = floor + (db - floor) * alpha
    }
}
