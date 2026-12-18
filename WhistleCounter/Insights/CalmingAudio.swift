import Foundation

/// Calming sounds made in code, so nothing needs bundling. Both stay well below the
/// cooker whistle band (1.5–6 kHz), so Earshot doesn't count its own calming sound.
enum CalmingAudio {
    static let sampleRate = 22_050

    /// 10 s of soft brown noise that loops: white noise run through a leaky integrator,
    /// which leaves mostly low rumble, like distant surf.
    static func brownNoiseSamples(seconds: Double = 10, seed: UInt64 = 7) -> [Float] {
        var random = SeededRandom(seed: seed)
        var level: Float = 0
        let count = Int(seconds * Double(sampleRate))
        var samples = (0..<count).map { _ -> Float in
            level = (level + 0.02 * Float.random(in: -1...1, using: &random)) / 1.02
            return level * 3.5
        }
        let peak = samples.map(abs).max() ?? 1
        if peak > 0 { samples = samples.map { $0 / peak * 0.5 } }
        return fadeEnds(samples)
    }

    /// 5 s of a low 174 Hz hum that swells and fades once. 174 Hz × 5 s is a whole number
    /// of cycles, so the loop has no click.
    static func softToneSamples() -> [Float] {
        let count = 5 * sampleRate
        return (0..<count).map { index in
            let time = Double(index) / Double(sampleRate)
            let swell = 0.35 + 0.25 * sin(2 * .pi * time / 5 - .pi / 2)
            return Float(sin(2 * .pi * 174 * time) * swell)
        }
    }

    static func brownNoiseWav() -> Data { wav(brownNoiseSamples()) }
    static func softToneWav() -> Data { wav(softToneSamples()) }

    /// 20 ms fades so the loop point doesn't click.
    private static func fadeEnds(_ samples: [Float]) -> [Float] {
        let fade = min(samples.count / 2, sampleRate / 50)
        guard fade > 0 else { return samples }
        var faded = samples
        for index in 0..<fade {
            let gain = Float(index) / Float(fade)
            faded[index] *= gain
            faded[samples.count - 1 - index] *= gain
        }
        return faded
    }

    /// 16-bit mono PCM WAV.
    static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let dataSize = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36) + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16))
        append(UInt16(1)); append(UInt16(1))                         // PCM, mono
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2))   // byte rate
        append(UInt16(2)); append(UInt16(16))                        // block align, bits
        data.append(contentsOf: Array("data".utf8)); append(dataSize)
        for sample in samples { append(Int16(max(-1, min(1, sample)) * Float(Int16.max))) }
        return data
    }
}

/// Same noise every time, so the sound (and its test) never changes between launches.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed }

    /// xorshift64*
    mutating func next() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 0x2545_F491_4F6C_DD1D
    }
}
