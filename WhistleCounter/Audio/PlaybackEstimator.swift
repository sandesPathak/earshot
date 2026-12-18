import Foundation

/// Where a sound seems to be coming from.
enum SoundSource: String, Equatable, Codable {
    case unknown
    /// Bass is missing: almost certainly a phone or laptop speaker.
    case smallSpeaker
    /// Full bass: a real voice or instrument in the room, or a big speaker (TV soundbar, hi-fi).
    case liveOrFullRange
}

/// Guesses whether what's playing is live or coming out of a small speaker, from how much
/// bass it has. Only loud-enough frames count, and it needs about a second of sound to decide.
final class PlaybackEstimator {
    // Calibrated in PlaybackEstimatorTests: live voices and instruments measured -5…+12 dB,
    // the same sounds through a simulated phone speaker -15…-38 dB. Laptop speakers fall
    // on both sides, so the app only claims "phone or small speaker".
    var smallSpeakerBelowDb: Float = -13
    var fullRangeAboveDb: Float = -8
    /// Frames must be this far above the room's background to count as "something playing".
    var activeAboveFloorDb: Float = 12

    private var floorDb: Float?
    private var recent: [Float] = []
    private var quietSeconds = 0.0
    private let maxFrames = 150   // about 3 s at the app's frame rate
    private let minFrames = 45    // about 1 s

    /// The latest median bass-to-mid value, for logging and tuning.
    private(set) var medianBassToMidDb: Float?

    func feed(_ frame: SpectrumFrame, dt: Double) -> SoundSource {
        guard let floor = floorDb else {
            floorDb = frame.totalDb
            return .unknown
        }
        // Background level: follows quickly when the room gets quieter, slowly when louder.
        let tau = frame.totalDb < floor ? 0.5 : 8.0
        floorDb = floor + (frame.totalDb - floor) * Float(min(1, dt / tau))

        if frame.totalDb > floor + activeAboveFloorDb {
            recent.append(frame.bassToMidDb)
            if recent.count > maxFrames { recent.removeFirst(recent.count - maxFrames) }
            quietSeconds = 0
        } else {
            quietSeconds += dt
            if quietSeconds > 5 { recent.removeAll(keepingCapacity: true) }
        }
        return estimate()
    }

    func reset() {
        floorDb = nil
        recent.removeAll()
        medianBassToMidDb = nil
    }

    private func estimate() -> SoundSource {
        guard recent.count >= minFrames else {
            medianBassToMidDb = nil
            return .unknown
        }
        let median = recent.sorted()[recent.count / 2]
        medianBassToMidDb = median
        if median < smallSpeakerBelowDb { return .smallSpeaker }
        if median > fullRangeAboveDb { return .liveOrFullRange }
        return .unknown
    }
}
