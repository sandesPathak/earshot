#if DEBUG
import Foundation

extension EventHooks {
    /// Debug builds with `-democlips` only: saves a made-up clip for each timeline row, so the
    /// play buttons can be screenshotted in the simulator (which has no live mic). Returns each
    /// row's clip, for a demo summary.
    func demoClips(for timeline: [Happening]) -> [UUID: UUID] {
        guard ProcessInfo.processInfo.arguments.contains("-democlips") else { return [:] }
        let library = ClipLibrary.shared
        library.isEnabled = true
        var result: [UUID: UUID] = [:]
        for happening in timeline.prefix(12) {
            let samples = Self.demoChirps(seconds: 10, rate: 16_000)
            guard let clip = ClipLibrary.encode(samples, sampleRate: 16_000, soundID: happening.soundID,
                                                happeningID: happening.id, at: happening.started,
                                                into: library.directory) else { continue }
            library.add(clip)
            result[happening.id] = clip.id
        }
        return result
    }

    /// Quiet noise with a few short tone bursts: something to hear, nothing like a real sound.
    private static func demoChirps(seconds: Double, rate: Double) -> [Float] {
        (0..<Int(seconds * rate)).map { i in
            let t = Double(i) / rate
            let burst = t.truncatingRemainder(dividingBy: 2) < 0.3 ? sin(2 * .pi * 660 * t) * 0.3 : 0
            return Float(burst + Double.random(in: -0.02...0.02))
        }
    }
}
#endif
