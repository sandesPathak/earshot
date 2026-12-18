import Accelerate

/// What teaching keeps from one FFT frame (about 21 ms). No audio samples are kept: only band
/// energies and a few numbers, which is enough to learn a sound and tune the whistle detector.
struct ClipFrame: Equatable {
    /// Log-mel band energies, in dB.
    var melDb: [Float]
    /// Level across the mel bands, in dB.
    var levelDb: Float
    /// The whistle detector's view of the same frame.
    var bandDb: Float
    var bandRatio: Float
    /// Loudest frequency anywhere from 400 Hz to 8 kHz.
    var dominantHz: Float
}

/// A short stretch of sound captured while teaching, frame by frame.
struct CapturedClip: Equatable {
    var frames: [ClipFrame] = []
    /// Time between frames (the FFT hop), in seconds.
    var frameSeconds: Double

    var duration: Double { Double(frames.count) * frameSeconds }

    /// Loudness over time for drawing a waveform: `bars` values from 0 (room level) to 1 (loudest).
    func envelope(bars: Int) -> [Float] {
        guard bars > 0, !frames.isEmpty else { return [] }
        let levels = frames.map(\.levelDb)
        let quiet = levels.percentile(0.1)
        let span = max((levels.max() ?? quiet) - quiet, 6)
        return (0..<bars).map { bar in
            let start = bar * levels.count / bars
            let end = max(start + 1, (bar + 1) * levels.count / bars)
            let loudest = levels[start..<min(end, levels.count)].max() ?? quiet
            return max(0, min(1, (loudest - quiet) / span))
        }
    }

    /// The matcher's frames: pairs of FFT frames averaged, about 43 ms each.
    func featureFrames() -> [FeatureFrame] {
        var pairer = FramePairer()
        return frames.compactMap { pairer.add($0) }
    }

    /// Runs raw samples through the same FFT and features the live pipeline uses.
    /// Used by the self-test demo and by unit tests.
    static func make(samples: [Float], sampleRate: Double, fftSize: Int = 2048) -> CapturedClip {
        let spectrum = SpectrumAnalyzer(fftSize: fftSize)
        let featurizer = FrameFeaturizer(fftSize: fftSize, sampleRate: sampleRate)
        let hop = fftSize / 2
        var clip = CapturedClip(frameSeconds: Double(hop) / sampleRate)
        var start = 0
        while start + fftSize <= samples.count {
            let frame = spectrum.analyze(samples[start..<start + fftSize], sampleRate: sampleRate,
                                         band: AudioPipeline.whistleBand)
            clip.frames.append(featurizer.frame(power: spectrum.power, spectrum: frame))
            start += hop
        }
        return clip
    }
}

/// Turns one FFT power spectrum into a ClipFrame.
struct FrameFeaturizer {
    let filterbank: MelFilterbank
    private let dominantBins: ClosedRange<Int>
    private let binHz: Double

    init(fftSize: Int, sampleRate: Double) {
        filterbank = MelFilterbank(fftSize: fftSize, sampleRate: sampleRate)
        binHz = sampleRate / Double(fftSize)
        let last = fftSize / 2 - 1
        dominantBins = min(last, Int(400 / binHz))...min(last, Int(8000 / binHz))
    }

    func frame(power: [Float], spectrum: SpectrumFrame) -> ClipFrame {
        let (db, level) = filterbank.bands(power: power)
        let peak = dominantBins.lowerBound + Int(vDSP.indexOfMaximum(power[dominantBins]).0)
        return ClipFrame(melDb: db, levelDb: level, bandDb: spectrum.bandDb, bandRatio: spectrum.bandRatio,
                         dominantHz: Float(Double(peak) * binHz))
    }
}

/// One step of the matcher: a spectral shape (see SpectralShape) and how loud it was.
struct FeatureFrame {
    var shape: [Float]
    var levelDb: Float
}

/// Halves the frame rate by averaging pairs of FFT frames: plenty for the rhythm of a chime
/// or a beep, and it makes each match check a quarter of the work.
struct FramePairer {
    private var held: ClipFrame?

    mutating func add(_ frame: ClipFrame) -> FeatureFrame? {
        guard let first = held else {
            held = frame
            return nil
        }
        held = nil
        let db = vDSP.multiply(0.5, vDSP.add(first.melDb, frame.melDb))
        return FeatureFrame(shape: SpectralShape.normalized(db), levelDb: max(first.levelDb, frame.levelDb))
    }

    mutating func reset() { held = nil }
}

extension Array where Element == Float {
    /// The value below which `fraction` of the elements fall (nearest rank). 0 when empty.
    func percentile(_ fraction: Double) -> Float {
        guard !isEmpty else { return 0 }
        let sorted = self.sorted()
        let rank = Int((Double(sorted.count - 1) * fraction).rounded())
        return sorted[Swift.max(0, Swift.min(sorted.count - 1, rank))]
    }
}
