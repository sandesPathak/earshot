import Accelerate
import Foundation

// How Earshot learns a sound, and why it doesn't train a model.
//
// iOS 15+ does ship CreateML's MLSoundClassifier (it's in the iPhoneOS SDK), but it is a poor
// fit here: it needs at least two labelled classes, trains on audio files (so the user's
// recordings would have to be kept), splits off validation data that 3–5 examples can't
// spare, can't run in the Simulator, and the result would need a second SNAudioStreamAnalyzer
// running beside the built-in one. With 3–5 short examples and no negatives, a template
// matcher is more dependable: each example becomes a fingerprint, a sequence of loudness-free
// log-mel spectral shapes, and live audio is compared to it with dynamic time warping (DTW),
// which tolerates small changes in speed. An energy gate keeps it idle in a quiet room, and
// the threshold is set from the room-sound recording made while teaching.

/// One example of a taught sound: its spectral shapes over time, about 43 ms apart.
struct SoundTemplate: Codable, Equatable {
    /// Unit-length shapes, one row of `bandCount` values per frame, stored flat.
    var shapes: [Float]
    var bandCount: Int
    /// How far each frame stood above the room, 0 (room level) to 1 (clearly loud). This keeps
    /// the gaps between beeps in the fingerprint, so one long beep can't pass for three short ones.
    var activity: [Float]

    var frameCount: Int { bandCount == 0 ? 0 : shapes.count / bandCount }

    init(shapes: [Float], bandCount: Int, activity: [Float]? = nil) {
        self.shapes = shapes
        self.bandCount = bandCount
        self.activity = activity ?? [Float](repeating: 1, count: bandCount == 0 ? 0 : shapes.count / bandCount)
    }

    init(frames: [FeatureFrame], floorDb: Float) {
        self.init(shapes: frames.flatMap(\.shape), bandCount: frames.first?.shape.count ?? 0,
                  activity: frames.map { Self.activity($0.levelDb, floorDb: floorDb) })
    }

    static func activity(_ levelDb: Float, floorDb: Float) -> Float {
        max(0, min(1, (levelDb - floorDb) / FingerprintMatcher.activitySpanDb))
    }

    // Stored as raw 32-bit floats: a quarter of the size of a JSON number list.
    private enum CodingKeys: String, CodingKey { case shapes, bandCount, activity }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let bandCount = try container.decode(Int.self, forKey: .bandCount)
        let shapes = Self.floats(try container.decode(Data.self, forKey: .shapes))
        let activity = try container.decodeIfPresent(Data.self, forKey: .activity).map(Self.floats)
        self.init(shapes: shapes, bandCount: bandCount, activity: activity)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bandCount, forKey: .bandCount)
        try container.encode(Self.data(shapes), forKey: .shapes)
        try container.encode(Self.data(activity), forKey: .activity)
    }

    private static func floats(_ data: Data) -> [Float] { data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
    private static func data(_ floats: [Float]) -> Data { floats.withUnsafeBufferPointer { Data(buffer: $0) } }
}

/// Cuts the sound itself out of a teaching recording.
enum FingerprintBuilder {
    /// Longer sounds are matched on their first 4 s: the start is the most distinctive part.
    static let maxSeconds = 4.0
    /// The sound must stand this far above the quietest part of the recording.
    static let minRiseDb: Float = 12
    /// Frames this far above the recording's quiet level count as part of the sound...
    static let activeAboveFloorDb: Float = 10
    /// ...unless they are this far below its loudest moment (a long fading tail).
    static let activeBelowPeakDb: Float = 30
    static let minFrames = 3

    /// The sound's fingerprint, or nil when nothing clear stood out from the room.
    static func template(from clip: CapturedClip) -> SoundTemplate? {
        let frames = clip.featureFrames()
        let levels = frames.map(\.levelDb)
        guard let range = activeRange(levels) else { return nil }
        let frameSeconds = clip.frameSeconds * 2
        let maxFrames = max(minFrames, Int(maxSeconds / frameSeconds))
        let end = min(range.upperBound, range.lowerBound + maxFrames - 1)
        return SoundTemplate(frames: Array(frames[range.lowerBound...end]), floorDb: levels.percentile(0.1))
    }

    /// First to last loud frame, padded by one frame each side.
    static func activeRange(_ levels: [Float]) -> ClosedRange<Int>? {
        guard let peak = levels.max() else { return nil }
        let floor = levels.percentile(0.1)
        guard peak - floor >= minRiseDb else { return nil }
        let threshold = max(floor + activeAboveFloorDb, peak - activeBelowPeakDb)
        guard let first = levels.firstIndex(where: { $0 >= threshold }),
              let last = levels.lastIndex(where: { $0 >= threshold }) else { return nil }
        let range = max(0, first - 1)...min(levels.count - 1, last + 1)
        return range.count >= minFrames ? range : nil
    }
}

/// Scores how well a stretch of live audio matches a template.
enum FingerprintMatcher {
    /// Extra cost for stretching or squeezing time by one frame, so a short blip can't pass
    /// for a long sound by being reused for every frame of the template.
    static let stepPenalty: Float = 0.3
    /// How much a loud frame lined up with a quiet one costs, on top of their spectral difference.
    static let activityWeight: Float = 0.5
    /// A frame this far above the room counts as fully loud (activity 1).
    static let activitySpanDb: Float = 15

    /// Mean cosine similarity along the best alignment of the whole template against any part
    /// of `window` (subsequence DTW), less a cost where loud and quiet frames are lined up.
    /// About 1 for the same sound, near 0 for an unrelated one. `activity` holds one value per
    /// window frame (see SoundTemplate.activity). Cost is O(templateFrames × windowFrames × bands).
    static func score(_ template: SoundTemplate, window: [Float], activity: [Float]? = nil,
                      windowFrames: Int) -> Float {
        let rows = template.frameCount, columns = windowFrames, bands = template.bandCount
        guard rows > 0, columns > 0, window.count == columns * bands else { return 0 }
        let windowActivity = activity ?? [Float](repeating: 1, count: columns)
        guard windowActivity.count == columns, template.activity.count == rows else { return 0 }

        // Every template frame against every window frame in one matrix multiply.
        var transposed = [Float](repeating: 0, count: window.count)
        vDSP_mtrans(window, 1, &transposed, 1, vDSP_Length(bands), vDSP_Length(columns))
        var similarity = [Float](repeating: 0, count: rows * columns)
        vDSP_mmul(template.shapes, 1, transposed, 1, &similarity, 1,
                  vDSP_Length(rows), vDSP_Length(columns), vDSP_Length(bands))

        // Cumulative cost, one row at a time. Row 0 may start at any column (subsequence match).
        func cost(_ row: Int, _ column: Int) -> Float {
            1 - similarity[row * columns + column]
                + activityWeight * abs(template.activity[row] - windowActivity[column])
        }
        var previous = (0..<columns).map { cost(0, $0) }
        var current = [Float](repeating: 0, count: columns)
        for row in 1..<max(1, rows) {
            for column in 0..<columns {
                let cost = cost(row, column)
                var best = previous[column] + stepPenalty
                if column > 0 {
                    best = min(best, previous[column - 1], current[column - 1] + stepPenalty)
                }
                current[column] = cost + best
            }
            swap(&previous, &current)
        }
        return 1 - (previous.min() ?? Float(rows)) / Float(rows)
    }
}
