#if DEBUG
import Foundation

/// Debug builds only: synthesized recordings for showing the teaching screens in the Simulator.
enum TeachDemo {
    private static let rate = 48_000.0

    /// Four takes of a two-note chime at different distances.
    static func chimeClips() -> [CapturedClip] {
        [1, 0.7, 0.5, 0.85].enumerated().map { take, gain in
            clip(silence(0.6 + 0.2 * Double(take)) + chime(gain: Float(gain)) + silence(1))
        }
    }

    static func roomClip() -> CapturedClip { clip(silence(5)) }

    /// A cooker whistle at 2.9 kHz with a little wobble.
    static func whistleClip() -> CapturedClip {
        let whistle = (0..<Int(2.2 * rate)).map { i -> Float in
            let t = Double(i) / rate
            return 0.25 * Float(sin(2 * .pi * (2900 * t + 3 * sin(2 * .pi * 4 * t))))
        }
        return clip(silence(1.5) + whistle + silence(1.5))
    }

    private static func chime(gain: Float) -> [Float] {
        [(784.0, 0.6), (622.0, 1.0)].flatMap { hz, seconds in
            (0..<Int(seconds * rate)).map { i -> Float in
                let t = Double(i) / rate
                return gain * 0.3 * Float(exp(-t / 0.7) * (sin(2 * .pi * hz * t) + 0.5 * sin(4 * .pi * hz * t)))
            }
        }
    }

    private static func silence(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(seconds * rate)) }

    /// Adds faint room noise so the clip looks like a real recording.
    private static func clip(_ samples: [Float]) -> CapturedClip {
        var generator = SystemRandomNumberGenerator()
        let noisy = samples.map { $0 + Float.random(in: -0.003...0.003, using: &generator) }
        return CapturedClip.make(samples: noisy, sampleRate: rate)
    }
}
#endif
