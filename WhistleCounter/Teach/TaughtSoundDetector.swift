import Foundation

/// A taught sound ready to listen for.
struct TaughtSoundModel {
    let soundID: String
    let templates: [SoundTemplate]
    /// Score needed to count as heard (see FingerprintMatcher.score).
    let threshold: Float

    var longestTemplate: Int { templates.map(\.frameCount).max() ?? 0 }
}

/// Listens for taught sounds in the stream of feature frames (about 23 a second).
/// It stays idle until something rises above the room's level, so a quiet room costs
/// almost nothing; when it does check, it compares the last few seconds with every template.
final class TaughtSoundDetector {
    struct Evaluation: Equatable {
        let soundID: String
        let score: Float
        let fired: Bool
    }

    /// A frame this far above the room's level counts as loud.
    static let gateDb: Float = 10
    /// Check for a match every this many frames (about 0.17 s).
    static let checkEvery = 4
    /// The live window is this much longer than a template, so a slower playback still fits.
    static let windowStretch = 1.4

    let models: [TaughtSoundModel]
    let frameSeconds: Double
    private(set) var noiseFloorDb: Float?
    private var shapes: [[Float]] = []
    private var levels: [Float] = []
    private var activity: [Float] = []
    private let capacity: Int
    private var framesUntilCheck = checkEvery
    /// Frames left before each sound can count again, so one doorbell never counts twice.
    private var cooldowns: [String: Int] = [:]

    init(models: [TaughtSoundModel] = [], frameSeconds: Double = 2048.0 / 48_000) {
        self.models = models
        self.frameSeconds = frameSeconds
        capacity = (models.map { Self.windowLength(for: $0.longestTemplate) }.max() ?? 0)
    }

    static func windowLength(for templateFrames: Int) -> Int {
        Int(Double(templateFrames) * windowStretch) + 4
    }

    /// Starts the room level from a known value instead of the first frame (used by the
    /// self-test, whose recordings may start right on the sound).
    func primeFloor(_ db: Float) { noiseFloorDb = db }

    func reset() {
        noiseFloorDb = nil
        shapes = []
        levels = []
        activity = []
        cooldowns = [:]
        framesUntilCheck = Self.checkEvery
    }

    /// Feed one frame. Returns a score for each sound checked on this frame (none on most frames).
    func feed(_ frame: FeatureFrame) -> [Evaluation] {
        guard !models.isEmpty else { return [] }
        updateFloor(frame.levelDb)
        shapes.append(frame.shape)
        levels.append(frame.levelDb)
        activity.append(SoundTemplate.activity(frame.levelDb, floorDb: noiseFloorDb ?? frame.levelDb))
        if shapes.count > capacity {
            shapes.removeFirst(shapes.count - capacity)
            levels.removeFirst(levels.count - capacity)
            activity.removeFirst(activity.count - capacity)
        }
        for key in cooldowns.keys { cooldowns[key]! -= 1 }

        framesUntilCheck -= 1
        guard framesUntilCheck <= 0 else { return [] }
        framesUntilCheck = Self.checkEvery
        return models.compactMap(evaluate)
    }

    private func evaluate(_ model: TaughtSoundModel) -> Evaluation? {
        guard (cooldowns[model.soundID] ?? 0) <= 0, let floor = noiseFloorDb else { return nil }
        let length = min(shapes.count, Self.windowLength(for: model.longestTemplate))
        let recentLevels = levels.suffix(length)
        let loudFrames = recentLevels.filter { $0 >= floor + Self.gateDb }.count
        // Most of the shortest template's length must be loud before it's worth comparing.
        let shortest = model.templates.map(\.frameCount).min() ?? 0
        guard loudFrames >= max(2, shortest / 2) else { return nil }

        let window = Array(shapes.suffix(length).joined())
        let windowActivity = Array(activity.suffix(length))
        let score = model.templates.map {
            FingerprintMatcher.score($0, window: window, activity: windowActivity, windowFrames: length)
        }.max() ?? 0
        let fired = score >= model.threshold
        if fired { cooldowns[model.soundID] = model.longestTemplate + Int(1 / frameSeconds) }
        return Evaluation(soundID: model.soundID, score: score, fired: fired)
    }

    /// Follows the room's level like the whistle detector: falls quickly, rises slowly, and
    /// barely moves while something loud is going on so a long sound isn't taken for the room.
    private func updateFloor(_ db: Float) {
        guard let floor = noiseFloorDb else {
            noiseFloorDb = db
            return
        }
        let timeConstant: Double = db < floor ? 0.5 : db < floor + Self.gateDb ? 4 : 30
        let alpha = Float(min(1, frameSeconds / timeConstant))
        noiseFloorDb = floor + (db - floor) * alpha
    }
}
