import Foundation

/// The result of teaching: fingerprints, the threshold chosen, and how the self-test went.
struct TeachingOutcome: Equatable {
    var templates: [SoundTemplate]
    var threshold: Float
    /// Recordings recognised when each one was left out of the fingerprints (an honest test).
    var recognised: Int
    var total: Int
    /// Matches in the room-sound recording, where there should be none.
    var falseMatches: Int

    /// "Recognised 5 of 5 recordings, 0 false matches in background"
    var summary: String {
        let matches = falseMatches == 1 ? "1 false match" : "\(falseMatches) false matches"
        return "Recognised \(recognised) of \(total) recordings, \(matches) in background"
    }

    /// Good enough to rely on: at most one miss and nothing heard in the room sound.
    var isReliable: Bool { falseMatches == 0 && recognised >= total - 1 && recognised >= 2 }
}

/// Builds a taught sound from 3–5 examples and a few seconds of room sound, then tests it.
enum SoundTeacher {
    /// Never accept a weaker match than this, however quiet the room recording was.
    static let baseThreshold: Float = 0.6
    /// Stay this far above the best match found in the room sound.
    static let backgroundMargin: Float = 0.08
    /// The threshold may rise toward the examples' own scores, but stays this far below the
    /// weakest so the sound is still heard from across the room.
    static let positiveMargin: Float = 0.15
    static let maxThreshold: Float = 0.85
    static let minExamples = 2

    /// Nil when fewer than two recordings had a clear sound in them.
    static func learn(examples: [CapturedClip], background: CapturedClip?) -> TeachingOutcome? {
        let usable = examples.compactMap { clip in FingerprintBuilder.template(from: clip).map { (clip, $0) } }
        guard usable.count >= minExamples else { return nil }
        let templates = usable.map(\.1)

        // Leave-one-out: each recording against the fingerprints of the others.
        let positiveScores = usable.indices.map { held in
            bestScore(of: usable[held].0, templates: templates.enumerated().filter { $0.offset != held }.map(\.element))
        }
        let backgroundScore = background.map { bestScore(of: $0, templates: templates) } ?? 0
        let threshold = chooseThreshold(positives: positiveScores, background: backgroundScore)

        let recognised = positiveScores.filter { $0 >= threshold }.count
        let falseMatches = background.map { matches(in: $0, templates: templates, threshold: threshold) } ?? 0
        return TeachingOutcome(templates: templates, threshold: threshold, recognised: recognised,
                               total: examples.count, falseMatches: falseMatches)
    }

    static func chooseThreshold(positives: [Float], background: Float) -> Float {
        let weakest = positives.min() ?? baseThreshold
        let wanted = max(baseThreshold, background + backgroundMargin, weakest - positiveMargin)
        return min(wanted, maxThreshold)
    }

    /// The best score any check reached while streaming the clip, as the live detector would.
    static func bestScore(of clip: CapturedClip, templates: [SoundTemplate]) -> Float {
        let detector = makeDetector(clip, templates: templates, threshold: .infinity)
        return clip.featureFrames().flatMap(detector.feed).map(\.score).max() ?? 0
    }

    /// How many times the live detector would count the sound in this clip.
    static func matches(in clip: CapturedClip, templates: [SoundTemplate], threshold: Float) -> Int {
        let detector = makeDetector(clip, templates: templates, threshold: threshold)
        return clip.featureFrames().flatMap(detector.feed).filter(\.fired).count
    }

    private static func makeDetector(_ clip: CapturedClip, templates: [SoundTemplate],
                                     threshold: Float) -> TaughtSoundDetector {
        let model = TaughtSoundModel(soundID: "test", templates: templates, threshold: threshold)
        let detector = TaughtSoundDetector(models: [model], frameSeconds: clip.frameSeconds * 2)
        detector.primeFloor(clip.frames.map(\.levelDb).percentile(0.1))
        return detector
    }
}
