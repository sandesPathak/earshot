import AVFoundation
@testable import WhistleCounter

/// Deterministic test audio for the teach tests: chimes, beeps, tones and room noise.
struct TeachSynth {
    static let rate = 48_000.0
    private var rng: SeededGenerator

    init(seed: UInt64 = 7) { rng = SeededGenerator(seed: seed) }

    /// Notes with harmonics and a bell-like decay, e.g. a two-tone "ding-dong" doorbell.
    func chime(_ notes: [(hz: Double, seconds: Double)], decay: Double = 0.7, amplitude: Float = 0.3,
               tempo: Double = 1) -> [Float] {
        notes.flatMap { note -> [Float] in
            (0..<Int(note.seconds * tempo * Self.rate)).map { i in
                let t = Double(i) / Self.rate
                let envelope = exp(-t / decay) * min(1, t / 0.005)
                let tone = sin(2 * .pi * note.hz * t) + 0.5 * sin(4 * .pi * note.hz * t) + 0.25 * sin(6 * .pi * note.hz * t)
                return amplitude * Float(envelope * tone / 1.75)
            }
        }
    }

    /// A steady tone, like an appliance beep.
    func tone(_ hz: Double, seconds: Double, amplitude: Float = 0.3) -> [Float] {
        (0..<Int(seconds * Self.rate)).map { amplitude * Float(sin(2 * .pi * hz * Double($0) / Self.rate)) }
    }

    /// Beeps separated by gaps, like a washing machine's end-of-cycle tune.
    func beeps(_ hz: [Double], on: Double, off: Double, amplitude: Float = 0.3) -> [Float] {
        hz.flatMap { tone($0, seconds: on, amplitude: amplitude) + silence(off) }
    }

    func silence(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(seconds * Self.rate)) }

    /// Soft room noise (low-passed white noise), added to everything so nothing is digitally silent.
    mutating func roomNoise(_ seconds: Double, amplitude: Float = 0.004) -> [Float] {
        var last: Float = 0
        return (0..<Int(seconds * Self.rate)).map { _ in
            last = 0.8 * last + 0.2 * Float.random(in: -1...1, using: &rng)
            return amplitude * 4 * last
        }
    }

    /// `sound` placed `lead` seconds into room noise, with a quiet tail after it.
    mutating func inRoom(_ sound: [Float], lead: Double = 0.8, tail: Double = 0.8, gain: Float = 1,
                         noise: Float = 0.004) -> [Float] {
        let padded = silence(lead) + sound.map { $0 * gain } + silence(tail)
        return zip(padded, roomNoise(Double(padded.count) / Self.rate, amplitude: noise)).map { $0 + $1 }
    }

    mutating func clip(_ samples: [Float]) -> CapturedClip {
        CapturedClip.make(samples: samples, sampleRate: Self.rate)
    }

    /// A clip from TestSounds/, as mono floats.
    static func testSound(_ file: String) throws -> [Float] {
        let url = Bundle(for: BundleMarker.self).url(forResource: "TestSounds", withExtension: nil)!
            .appendingPathComponent(file)
        let audio = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length))!
        try audio.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    private final class BundleMarker {}
}

/// SplitMix64: the same "random" noise on every run.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
